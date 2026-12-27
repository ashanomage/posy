// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./Base.sol";

interface IPaid { function uniswapV3SwapCallback(int256, int256, bytes calldata) external; }

/// @notice The rules leg of a basket ("ghost leg"): a composite leg that is a small program instead of an asset. It gives
///         a Montra composite what composites do not have: a fee for making new shares, a limit on how many there can be,
///         an opening time, and a way for anyone to feed HYPE into every share, slowly.
/// @dev Worth exactly nothing. A unit is permission to make one share, and lives only inside the transaction that buys
///      it: outside the basket, balances are transient storage. So nobody can hold, sell or hoard one, and a basket with
///      a limit cannot be blocked by buying permissions and not using them. It cannot trap anyone: `redeem` can skip any
///      leg, and this one's own transfer out has no condition to fail on. No owner; nothing here can change.
contract Rules is Base {
    string public constant name = "Posy rules";
    string public constant symbol = "RULES";
    uint8 public constant decimals = 18;
    uint256 public constant DRIP = 1 days; // what is fed in reaches the shares over this long

    address public immutable book;
    address public immutable composites;
    address public immutable wrapped;
    address public immutable platform;
    uint256 public immutable platformBps;

    address public maker;       // gets the maker's part of the fee
    uint16 public toHolders;    // part of the fee, after the platform's, that feeds the shares instead (of 10,000)
    uint64 public opensAt;
    address public composite;   // the basket, set by its own creation and never again
    uint256 public fee;         // HYPE for one new share
    uint256 public cap;         // the most shares there can be, 0 for no limit
    uint256 private held;       // units inside the basket: the only ones that outlive a transaction

    uint256 public streaming;   // WHYPE still to reach the shares
    uint64 public streamEnd;
    uint64 public streamAt;     // counted up to here
    uint256 public ready;       // WHYPE that the basket can collect now
    uint256 public fedTotal;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Entered(uint256 shares, uint256 paid, uint256 toMaker, uint256 toShares);
    event Fed(address indexed by, uint256 amount);
    error NotOpenYet(uint256 opensAt);
    error SoldOut(uint256 left);
    error WrongPayment(uint256 sent, uint256 need);
    error Unpaid();
    error OneWay();
    error NoSuchUnits();
    error AlreadySet();

    constructor(address _composites, address _wrapped, address _platform, uint256 _bps) {
        book = msg.sender; composites = _composites; wrapped = _wrapped; platform = _platform; platformBps = _bps;
        maker = address(1); // the master copy is nobody's
    }
    /// Called once, by the rulebook, in the transaction that makes this copy. `first` units go to `to` for the first shares.
    function set(address _maker, uint256 _fee, uint16 _toHolders, uint256 _cap, uint64 _opensAt, address to, uint256 first) external {
        if (msg.sender != book || maker != address(0)) revert AlreadySet();
        maker = _maker; fee = _fee; toHolders = _toHolders; cap = _cap; opensAt = _opensAt;
        _add(to, first); assembly { tstore(1, first) } /* counted against the limit */ emit Transfer(address(0), to, first);
    }

    // ---- the token a composite sees
    function totalSupply() external view returns (uint256) { return held; }
    function balanceOf(address a) public view returns (uint256 v) { if (a == composite) return held; assembly { v := tload(or(shl(160, 1), a)) } }
    /// The basket and the factory that makes it take units from whoever calls them, so nobody has to approve anything.
    function allowance(address, address spender) external view returns (uint256) { return spender == composites || spender == composite ? type(uint256).max : 0; }
    function approve(address spender, uint256 v) external returns (bool) { emit Approval(msg.sender, spender, v); return true; }
    function transfer(address to, uint256 v) external returns (bool) {
        if (msg.sender == composite) { held -= v; emit Transfer(msg.sender, address(0), v); return true; } // leaving: the unit is spent
        _take(msg.sender, v); _add(to, v); emit Transfer(msg.sender, to, v); return true;
    }
    function transferFrom(address from, address to, uint256 v) external returns (bool) {
        if (composite == address(0) && msg.sender == composites) { if (v != 1e18) revert NoSuchUnits(); composite = to; } // the factory is filling the first share: one unit for it, or the count would be off
        if ((msg.sender != composites && msg.sender != composite) || to != composite) revert Unauthorized();
        _take(from, v); held += v; emit Transfer(from, to, v); return true;
    }
    function _add(address a, uint256 v) private { if (a == composite) { held += v; return; } assembly { let s := or(shl(160, 1), a) tstore(s, add(tload(s), v)) } }
    function _take(address a, uint256 v) private { uint256 b = balanceOf(a); if (b < v || a == composite) revert NoSuchUnits(); assembly { tstore(or(shl(160, 1), a), sub(b, v)) } }

    // ---- making new shares
    function cost(uint256 shares) public view returns (uint256 c) { c = (shares * fee + 1e18 - 1) / 1e18; if (c == 0) c = 1; }
    /// Shares that can still be made. Units bought and not yet used in this transaction count.
    function left() public view returns (uint256) {
        if (cap == 0) return type(uint256).max;
        uint256 out; assembly { out := tload(1) }
        uint256 used = IERC20(composite).totalSupply() + out; return used >= cap ? 0 : cap - used;
    }
    function _issue(address to, uint256 shares) private {
        if (composite == address(0)) revert Unauthorized();
        if (block.timestamp < opensAt) revert NotOpenYet(opensAt);
        uint256 l = left(); if (shares > l) revert SoldOut(l);
        // never subtracted when used: the share it makes is then counted twice, but only until the transaction ends
        if (cap != 0) assembly { tstore(1, add(tload(1), shares)) }
        _add(to, shares); emit Transfer(address(0), to, shares);
    }
    /// Buy permission for `shares` with HYPE. Use it in the same transaction or it is gone.
    function buy(address to, uint256 shares) external payable lock {
        uint256 c = cost(shares); if (msg.value != c) revert WrongPayment(msg.value, c);
        IWrapped(wrapped).deposit{value: c}();
        _issue(to, shares); _split(shares, c);
    }
    // Answers as a Uniswap v3 pool that sells units for WHYPE, so Montra's own zap can buy them on its way to a mint.
    function token0() public view returns (address) { return wrapped < address(this) ? wrapped : address(this); }
    function token1() public view returns (address) { return wrapped < address(this) ? address(this) : wrapped; }
    function swap(address to, bool zeroForOne, int256 amount, uint160, bytes calldata data) external lock returns (int256 a0, int256 a1) {
        bool z = wrapped < address(this); if (zeroForOne != z) revert OneWay();
        uint256 shares; uint256 c;
        if (amount < 0) { shares = uint256(-amount); c = cost(shares); }
        else { c = uint256(amount); if (fee == 0) revert OneWay(); shares = c * 1e18 / fee; }
        _issue(to, shares);
        (a0, a1) = z ? (int256(c), -int256(shares)) : (-int256(shares), int256(c));
        uint256 b = IERC20(wrapped).balanceOf(address(this));
        IPaid(msg.sender).uniswapV3SwapCallback(a0, a1, data);
        if (IERC20(wrapped).balanceOf(address(this)) < b + c) revert Unpaid();
        _split(shares, c);
    }
    function _split(uint256 shares, uint256 c) private {
        uint256 p = c * platformBps / 10000; uint256 h = (c - p) * toHolders / 10000; uint256 m = c - p - h;
        _stream(h); _send(wrapped, platform, p); _send(wrapped, maker, m);
        emit Entered(shares, c, m, h);
    }

    // ---- feeding every share
    /// Anyone can feed the basket: a person, a bot, another coin's fees. It reaches every share over the next day.
    function feed() external payable lock { if (msg.value == 0) return; IWrapped(wrapped).deposit{value: msg.value}(); _stream(msg.value); emit Fed(msg.sender, msg.value); }
    function _count() private {
        if (streaming > 0 && block.timestamp > streamAt) {
            uint256 due = block.timestamp >= streamEnd ? streaming : streaming * (block.timestamp - streamAt) / (streamEnd - streamAt);
            streaming -= due; ready += due;
        }
        streamAt = uint64(block.timestamp);
    }
    /// New money moves the end by its own weight only, so a speck cannot hold back what is already on its way.
    function _stream(uint256 v) private {
        if (v == 0) return;
        _count();
        uint256 togo = streaming > 0 ? streamEnd - block.timestamp : 0;
        streamEnd = uint64(block.timestamp + (streaming * togo + v * DRIP) / (streaming + v));
        streaming += v; fedTotal += v;
    }
    /// What the basket's `harvest`, and every mint, calls. Pays the basket and nobody else.
    function claimRewards(address to) external lock returns (uint256 v) {
        if (msg.sender != composite || to != composite) return 0;
        held = IERC20(to).totalSupply(); // one unit a share again, whatever was given to the basket or left in it
        _count(); v = ready; ready = 0; _send(wrapped, to, v);
    }
    function rewardAsset() external view returns (address) { return wrapped; }
    function earned(address who) external view returns (uint256 v) {
        if (who != composite || who == address(0)) return 0;
        v = ready; if (streaming > 0 && block.timestamp > streamAt) v += block.timestamp >= streamEnd ? streaming : streaming * (block.timestamp - streamAt) / (streamEnd - streamAt);
    }
}

/// @notice Makes rules legs and vouches for them. A leg `isGhost` says yes to is a copy of one fixed program, and is worth
///         exactly zero, so whoever values a basket can count it as nothing instead of as unknown.
contract Rulebook {
    Rules public immutable master;
    mapping(address leg => bool) public isGhost;
    event RulesMade(address indexed leg, address indexed maker, uint256 fee, uint16 toHolders, uint256 cap, uint64 opensAt);
    error BadRules();
    constructor(address _composites, address _wrapped, address _platform, uint256 _bps) { master = new Rules(_composites, _wrapped, _platform, _bps); }
    /// The first units go to the caller, to be used in this same transaction.
    function make(address maker, uint256 fee, uint16 toHolders, uint256 cap, uint64 opensAt, uint256 first) external returns (address leg) {
        if (maker == address(0) || maker == address(1) || toHolders > 10000 || (cap != 0 && cap < first) || fee > 1e24 || opensAt > block.timestamp + 365 days) revert BadRules();
        address m = address(master);
        assembly {
            mstore(0, or(shr(0xe8, shl(0x60, m)), 0x3d602d80600a3d3981f3363d3d373d3d3d363d73000000))
            mstore(0x20, or(shl(0x78, m), 0x5af43d82803e903d91602b57fd5bf3))
            leg := create(0, 0x09, 0x37)
        }
        if (leg == address(0)) revert BadRules();
        isGhost[leg] = true;
        Rules(leg).set(maker, fee, toHolders, cap, opensAt, msg.sender, first);
        emit RulesMade(leg, maker, fee, toHolders, cap, opensAt);
    }
}
