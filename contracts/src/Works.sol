// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./Base.sol";
import {FullMath} from "./lib/FullMath.sol";

interface ILocks { function locker() external view returns (ILocks); function locks(address) external view returns (address, int24, int24, uint128, uint128); }

/// @notice Holds one slot of a launch's fee splitter and does two jobs with it, as the creator chose at launch:
///         - burn: buy the coin in its own launch pool and destroy it;
///         - floor: buy shares of the coin's own basket and keep them. Anyone can burn coins for their part of what is kept.
/// @dev Anyone may run either job, once a minute for each pool, each run moving the price by about 0.5% at most, so there
///      is nothing in one block to sandwich. Over many blocks, somebody could push the price up and sell to a buyer that
///      keeps coming; so a run buys only at a price within reach of the last one it saw, a reach that grows about 0.5% a
///      minute. A price that has just jumped is waited out, and a coin that has really risen a lot is bought again only
///      after some hours. Holding a price up that long is not impossible, only slow and open to everyone else selling
///      into it. The price it remembers falls no faster than it rises, so one quick sale cannot stop it.
///      The floor pays against the coin's whole supply, the pool's part included: buying coins from the pool to cash them
///      in is worth it only when the coin trades under its floor, which is what a floor is for. It promises no price: the
///      shares behind each coin never fall, but what a share is worth can.
///      No owner. Money leaves only into the two pools, and shares only to whoever burns coins for them.
contract Works is Base {
    IPM public immutable pm;
    address public immutable launcher;
    uint256 public constant STEP = 9975; // sqrt price may move to 0.9975 of itself: about 0.5% in price
    uint256 public constant REST = 60;   // seconds between two runs in one pool
    uint256 public constant REACH = 20;  // the most minutes of growth one run may count

    struct Job { address splitter; address basket; uint16 floorBps; uint256 burnPot; uint256 floorPot; uint256 shares; uint256 burned; uint256 spentOnBurn; uint256 spentOnFloor; }
    struct Eye { uint192 seen; uint64 at; } // how dear the pool's token was, as a square root in Q96, and when
    mapping(address coin => Job) public jobs;
    mapping(bytes32 poolId => Eye) public eyes;

    event Watched(address indexed coin, address indexed basket, uint16 floorBps);
    event Burned(address indexed coin, uint256 spent, uint256 burned);
    event Raised(address indexed coin, address indexed basket, uint256 spent, uint256 shares);
    event CashedIn(address indexed coin, address indexed who, uint256 coins, uint256 shares);
    error TooSoon(uint256 readyAt);
    error NotOurs();
    error MovedTooFar();
    error LessThanAsked(uint256 got, uint256 min);

    constructor(IPM _pm) { pm = _pm; launcher = msg.sender; }
    receive() external payable {}

    function _basketKey(address basket) private pure returns (PoolKey memory) { return PoolKey(address(0), basket, 10000, 200, address(0)); }
    /// The launcher registers a coin once, in the launch itself, with the prices everything starts from.
    function watch(address coin, address basket, uint16 floorBps) external {
        if (msg.sender != launcher) revert Unauthorized();
        bytes32 id = ILaunchToken(coin).poolId();
        ISplitter s = ISplitter(ILaunchHook(ILaunchToken(coin).hook()).recipientOf(id));
        jobs[coin].splitter = address(s); eyes[id] = Eye(uint192(_dear(id, s.quote() < coin)), uint64(block.timestamp));
        if (floorBps > 0) { jobs[coin].basket = basket; jobs[coin].floorBps = floorBps; id = keccak256(abi.encode(_basketKey(basket))); eyes[id] = Eye(uint192(_dear(id, true)), uint64(block.timestamp)); }
        emit Watched(coin, basket, floorBps);
    }
    /// Bring in what the coin's fees have earned and divide it between the two jobs.
    function _gather(Job storage j, address q) private {
        ISplitter s = ISplitter(j.splitter);
        if (address(s) == address(0)) revert NotOurs();
        try s.distribute() {} catch {}
        uint256 due = s.owed(address(this));
        if (due == 0) return;
        uint256 b = _bal(q); s.collect(address(this), due);
        uint256 v = _bal(q) - b; uint256 f = v * j.floorBps / 10000; // counts what arrived, never what the splitter says
        j.floorPot += f; j.burnPot += v - f;
    }
    /// May this pool be bought in now? Also moves the remembered price along.
    function _look(bytes32 id, bool quoteFirst, uint256 notBefore) private returns (bool jumped, uint256 least) {
        Eye memory e = eyes[id];
        uint256 ready = e.at + REST; if (notBefore > ready) ready = notBefore;
        if (block.timestamp < ready) revert TooSoon(ready);
        uint256 now_ = _dear(id, quoteFirst); uint256 most = e.seen; least = most;
        uint256 steps = (block.timestamp - e.at) / REST; if (steps > REACH) steps = REACH;
        for (uint256 i; i < steps; ++i) { most = most * 10000 / STEP; least = least * STEP / 10000; }
        jumped = now_ > most;
        eyes[id] = Eye(uint192(jumped ? most : now_ < least ? least : now_), uint64(block.timestamp));
    }
    function _after(bytes32 id, bool quoteFirst, uint256 least) private { uint256 n = _dear(id, quoteFirst); if (n > least) eyes[id].seen = uint192(n); }

    /// Buy the coin back and burn it.
    function run(address coin) external lock returns (uint256 used, uint256 out) {
        Job storage j = jobs[coin];
        if (j.splitter == address(0)) revert NotOurs();
        address q = ISplitter(j.splitter).quote(); bytes32 id = ILaunchToken(coin).poolId(); address hook = ILaunchToken(coin).hook();
        ILaunchHook.PoolConfig memory c = ILaunchHook(hook).poolConfig(id);
        (bool jumped, uint256 least) = _look(id, q < coin, c.earlyBuyFeeUntil); // a buy in the anti-snipe window would be mostly fee
        _gather(j, q);
        uint256 v = j.burnPot;
        if (v == 0 || jumped) return (0, 0);
        (used, out) = abi.decode(pm.unlock(abi.encode(false, coin, q, hook, id, v, uint256(c.seedLiquidity))), (uint256, uint256));
        if (used == 0) return (0, 0);
        j.burnPot = v - used; j.burned += out; j.spentOnBurn += used;
        _after(id, q < coin, least);
        ILaunchToken(coin).burn(out);
        emit Burned(coin, used, out);
    }
    /// Buy basket shares for the coin's floor.
    function raise(address coin) external lock returns (uint256 used, uint256 out) {
        Job storage j = jobs[coin];
        if (j.floorBps == 0) revert NotOurs();
        bytes32 id = keccak256(abi.encode(_basketKey(j.basket)));
        (bool jumped, uint256 least) = _look(id, true, 0);
        _gather(j, address(0));
        uint256 v = j.floorPot;
        if (v == 0 || jumped) return (0, 0);
        (used, out) = abi.decode(pm.unlock(abi.encode(true, j.basket, address(0), address(0), id, v, uint256(0))), (uint256, uint256));
        j.floorPot = v - used;
        if (out == 0) return (used, 0);
        j.shares += out; j.spentOnFloor += used;
        _after(id, true, least);
        emit Raised(coin, j.basket, used, out);
    }
    /// What burning `coins` now pays, in basket shares.
    function worth(address coin, uint256 coins) public view returns (uint256) { return FullMath.mulDiv(jobs[coin].shares, coins, IERC20(coin).totalSupply()); }
    /// Burn coins for their part of the floor. Everyone who stays has exactly as many shares behind each coin as before.
    function cashIn(address coin, uint256 coins, uint256 minShares, address to) external lock returns (uint256 shares) {
        Job storage j = jobs[coin];
        if (j.floorBps == 0) revert NotOurs();
        shares = worth(coin, coins);
        if (shares < minShares || shares == 0) revert LessThanAsked(shares, minShares);
        (bool ok, bytes memory r) = coin.call(abi.encodeWithSelector(0x23b872dd, msg.sender, address(this), coins));
        if (!ok || (r.length > 0 && !abi.decode(r, (bool)))) revert TransferFailed(coin);
        ILaunchToken(coin).burn(coins);
        j.shares -= shares;
        _send(j.basket, to, shares);
        emit CashedIn(coin, msg.sender, coins, shares);
    }

    function unlockCallback(bytes calldata d) external returns (bytes memory) {
        if (msg.sender != address(pm)) revert Unauthorized();
        (bool floor, address token, address q, address hook, bytes32 id, uint256 v, uint256 liq) = abi.decode(d, (bool, address, address, address, bytes32, uint256, uint256));
        uint256 p = _price(id); bool z = q < token; int256 delta;
        // Both orders are sized from locked liquidity alone: what anyone can add for a moment does not make them larger.
        if (floor) { (,,, uint128 near, uint128 wide) = ILocks(launcher).locker().locks(token); liq = uint256(near) + wide; }
        uint256 cap = z ? FullMath.mulDiv(FullMath.mulDiv(liq, 1 << 96, p), 10000 - STEP, STEP) : FullMath.mulDiv(FullMath.mulDiv(liq, p, 1 << 96), 10000 - STEP, STEP);
        if (v > cap) v = cap;
        if (floor) delta = pm.swap(_basketKey(token), SwapParams(true, -int256(v), uint160(p * STEP / 10000)), ""); // a plain pool: a price limit is enough
        else {
            // The launch pool refuses an order it can fill only in part, so the order is sized to the step instead of
            // limited.
            if (v < 1000) return abi.encode(uint256(0), uint256(0));
            delta = pm.swap(PoolKey(z ? q : token, z ? token : q, 0x800000, 200, hook), SwapParams(z, -int256(v), z ? MIN_LIMIT : MAX_LIMIT), "");
        }
        int256 dq = z ? delta >> 128 : int256(int128(delta));
        int256 dt = z ? int256(int128(delta)) : delta >> 128;
        if (floor && dt == 0) { _pay(pm, q, dq < 0 ? uint256(-dq) : 0); return abi.encode(dq < 0 ? uint256(-dq) : 0, uint256(0)); }
        if (dq >= 0 || dt <= 0 || uint256(-dq) > v) revert MovedTooFar();
        uint256 n = _price(id);
        if (z ? n * 10000 < p * (STEP - 1) : n * (STEP - 1) > p * 10000) revert MovedTooFar();
        _pay(pm, q, uint256(-dq));
        pm.take(token, address(this), uint256(dt));
        return abi.encode(uint256(-dq), uint256(dt));
    }
    function _dear(bytes32 id, bool quoteFirst) private view returns (uint256) { uint256 p = _price(id); return quoteFirst ? (1 << 192) / p : p; }
    function _price(bytes32 id) private view returns (uint256) { return uint160(uint256(pm.extsload(keccak256(abi.encode(id, uint256(6)))))); }
}
