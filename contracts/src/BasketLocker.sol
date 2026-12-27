// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./Base.sol";
import {TickMath} from "./lib/TickMath.sol";
import {FullMath} from "./lib/FullMath.sol";

/// @notice Opens a basket's HYPE pool at what the basket costs, locks the liquidity for good, and pays the pool's
///         trading fees to the basket's creator. The pool is an ordinary Uniswap v4 pool with no hook, so any
///         wallet, bot or exchange can trade it and the fee is still earned here.
/// @dev No owner. Nothing here can take the liquidity out: every change it asks the pool for is an add or a zero.
///      Half the liquidity sits within about 3x of the opening price, where it trades best; the other half covers
///      every price there is, so the pool never runs dry however far the basket moves.
contract BasketLocker is Base {
    uint24 public constant FEE = 10000;
    int24 public constant SPACING = 200;
    int24 public constant HALF_RANGE = 11000; // about 3x either way
    int24 public constant EDGE = 500000;      // a price e^50 times higher or lower than one to one
    // Not the very widest: at the last ticks of a pool a stranger can use up all the room there is with dust, before the pool
    // even exists, and nothing more could be added there. This far in, that takes thousands of HYPE.
    uint256 public constant BPS = 10000;

    IPM public immutable pm;
    address public immutable launcher;
    address public immutable platform;
    uint256 public immutable platformBps;

    struct Lock { address creator; int24 lower; int24 upper; uint128 near; uint128 wide; }
    mapping(address basket => Lock) public locks;
    mapping(address who => mapping(address currency => uint256)) public owed;

    uint8 private constant PRICE = 0;
    uint8 private constant ADD = 1;
    uint8 private constant POKE = 2;

    event Opened(address indexed basket, address indexed creator, uint128 near, uint128 wide, uint160 sqrtPriceX96, uint256 hype, uint256 shares);
    event Collected(address indexed basket, uint256 hype, uint256 shares);
    event Claimed(address indexed who, address indexed currency, address to, uint256 amount);
    event CreatorMoved(address indexed basket, address indexed from, address indexed to);
    error AlreadyOpen();
    error PoolTaken();
    error NotOpen();
    error NothingToLock();

    /// Made by the launcher, in the launcher's own deployment.
    constructor(IPM _pm, address _platform, uint256 _bps) {
        pm = _pm; launcher = msg.sender; platform = _platform; platformBps = _bps;
    }
    receive() external payable { if (msg.sender != address(pm)) revert Unauthorized(); }

    function keyOf(address basket) public pure returns (PoolKey memory) { return PoolKey(address(0), basket, FEE, SPACING, address(0)); }

    /// Pull `shares` of the basket from the caller, take the HYPE sent, lock both. Change goes to `refund`.
    /// `cost` is the HYPE one share is worth; the pool opens there. Only the launcher calls this, for a basket it has just
    /// made, so nobody can name themselves the creator of someone else's basket.
    function open(address basket, address creator, uint256 shares, uint256 cost, address refund) external payable lock {
        if (msg.sender != launcher) revert Unauthorized();
        if (locks[basket].creator != address(0)) revert AlreadyOpen();
        if (creator == address(0) || cost == 0) revert NothingToLock();
        uint256 held = address(this).balance - msg.value; // other creators' fees: never part of this call's change
        (bool ok, bytes memory r) = basket.call(abi.encodeWithSelector(0x23b872dd, msg.sender, address(this), shares));
        if (!ok || !abi.decode(r, (bool))) revert TransferFailed(basket);
        // price = shares per HYPE, currency1 per currency0
        uint160 p = uint160(_sqrt(FullMath.mulDiv(1e18, 1 << 192, cost)));
        // Somebody can open this pool first, at any price, since a basket's address can be worked out ahead.
        try pm.initialize(keyOf(basket), p) {} catch { pm.unlock(abi.encode(PRICE, basket, p, shares)); }

        shares = IERC20(basket).balanceOf(address(this)); // no fees in this basket can be owed yet, so all of it is this call's
        int24 t = (TickMath.getTickAtSqrtPrice(p) / SPACING) * SPACING;
        Lock memory l = Lock(creator, t - HALF_RANGE, t + HALF_RANGE, 0, 0);
        l.near = _liquidity(p, l.lower, l.upper, msg.value / 2, shares / 2);
        l.wide = _liquidity(p, -EDGE, EDGE, msg.value / 2, shares / 2);
        locks[basket] = l;
        pm.unlock(abi.encode(ADD, basket, uint160(0), uint256(0)));

        uint256 left = IERC20(basket).balanceOf(address(this));
        uint256 change = address(this).balance - held;
        emit Opened(basket, creator, l.near, l.wide, p, change > msg.value ? 0 : msg.value - change, shares - left);
        _send(basket, refund, left);
        _send(address(0), refund, change);
    }
    /// What two amounts buy of a range, a hair under so the pool never asks for more than there is.
    function _liquidity(uint160 p, int24 lower, int24 upper, uint256 hype, uint256 shares) private pure returns (uint128) {
        uint160 a = TickMath.getSqrtPriceAtTick(lower);
        uint160 b = TickMath.getSqrtPriceAtTick(upper);
        if (p <= a || p >= b) revert NothingToLock();
        uint256 l0 = FullMath.mulDiv(FullMath.mulDiv(hype, p, 1 << 96), b, b - p);
        uint256 l1 = FullMath.mulDiv(shares, 1 << 96, p - a);
        uint256 liq = l0 < l1 ? l0 : l1;
        if (liq < 1e6 || liq > type(uint128).max) revert NothingToLock();
        return uint128(liq - liq / 1e9 - 1);
    }

    /// Anyone may move a pool's earned fees to the people they belong to.
    function collect(address basket) public lock returns (uint256 hype, uint256 shares) {
        address creator = locks[basket].creator;
        if (creator == address(0)) revert NotOpen();
        (hype, shares) = abi.decode(pm.unlock(abi.encode(POKE, basket, uint160(0), uint256(0))), (uint256, uint256));
        _credit(creator, address(0), hype);
        _credit(creator, basket, shares);
        emit Collected(basket, hype, shares);
    }
    function claim(address currency, address to) public lock returns (uint256 v) {
        if (to == address(0)) revert Unauthorized();
        v = owed[msg.sender][currency];
        owed[msg.sender][currency] = 0;
        _send(currency, to, v);
        emit Claimed(msg.sender, currency, to, v);
    }
    /// Everything a creator is owed by some baskets, in one transaction: fees moved first, then paid.
    function claimMany(address[] calldata baskets, address to) external {
        for (uint256 i; i < baskets.length; ++i) { collect(baskets[i]); claim(baskets[i], to); }
        claim(address(0), to);
    }
    /// The creator's fees, and only those, can be handed to somebody else. The liquidity cannot.
    function moveCreator(address basket, address to) external lock {
        if (locks[basket].creator != msg.sender || to == address(0)) revert Unauthorized();
        locks[basket].creator = to;
        emit CreatorMoved(basket, msg.sender, to);
    }

    function _credit(address creator, address c, uint256 v) private {
        if (v == 0) return;
        uint256 cut = v * platformBps / BPS;
        owed[platform][c] += cut;
        owed[creator][c] += v - cut;
    }
    function unlockCallback(bytes calldata d) external returns (bytes memory) {
        if (msg.sender != address(pm)) revert Unauthorized();
        (uint8 op, address basket, uint160 want, uint256 shares) = abi.decode(d, (uint8, address, uint160, uint256));
        if (op == PRICE) { _toPrice(basket, want, shares); return ""; }
        Lock memory l = locks[basket];
        (uint256 a0, uint256 a1) = _touch(basket, l.lower, l.upper, op == ADD ? l.near : 0);
        (uint256 b0, uint256 b1) = _touch(basket, -EDGE, EDGE, op == ADD ? l.wide : 0);
        return abi.encode(a0 + b0, a1 + b1);
    }
    function _touch(address basket, int24 lo, int24 hi, uint128 add) private returns (uint256 g0, uint256 g1) {
        (int256 delta,) = pm.modifyLiquidity(keyOf(basket), ModifyParams(lo, hi, int256(uint256(add)), 0), "");
        int256 d0 = delta >> 128; int256 d1 = int128(delta);
        if (d0 < 0) _pay(pm, address(0), uint256(-d0));
        if (d1 < 0) _pay(pm, basket, uint256(-d1));
        if (d0 > 0) { g0 = uint256(d0); pm.take(address(0), address(this), g0); }
        if (d1 > 0) { g1 = uint256(d1); pm.take(basket, address(this), g1); }
    }
    /// Put a pool somebody opened first at the right price. An empty one moves for free. Before a basket exists only
    /// HYPE can be put in its pool, on the side that pays more than cost for a share: that is sold into, never bought.
    function _toPrice(address basket, uint160 want, uint256 shares) private {
        bytes32 slot = keccak256(abi.encode(keccak256(abi.encode(keyOf(basket))), uint256(6)));
        uint160 at = uint160(uint256(pm.extsload(slot)));
        if (at == want) return;
        bool down = want < at;
        int256 delta = pm.swap(keyOf(basket), SwapParams(down, down ? -1e18 : -int256(shares), want), "");
        int256 d0 = delta >> 128; int256 d1 = int128(delta);
        if (d0 < 0 || d1 > 0 || uint160(uint256(pm.extsload(slot))) != want) revert PoolTaken();
        if (d1 < 0) _pay(pm, basket, uint256(-d1));
        if (d0 > 0) pm.take(address(0), address(this), uint256(d0));
    }
    function _sqrt(uint256 x) private pure returns (uint256 z) {
        if (x == 0) return 0;
        z = 1 << 128; if (x < z) z = x;
        uint256 y = (z + x / z) / 2;
        while (y < z) { z = y; y = (z + x / z) / 2; }
    }
}
