// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./Base.sol";
import {BasketLocker} from "./BasketLocker.sol";
import {Works} from "./Works.sol";
import {Rulebook} from "./Rules.sol";
import {FullMath} from "./lib/FullMath.sol";

/// @notice One transaction: a coin on Montra, a basket that holds it with anything else, and the basket's own market.
/// @dev Holds nothing between calls and has no owner. What it makes belongs to the caller from the first block.
///      Deploying it also deploys the three contracts it works with. The Feeder needs only the rulebook and stands alone.
contract PosyLauncher is Base {
    IPM public immutable pm;
    ILaunchFactory public immutable launchpad;
    ICompositeFactory public immutable composites;
    BasketLocker public immutable locker;
    address public immutable wrapped;
    Works public immutable works;
    Rulebook public immutable book;
    address public immutable platform;
    uint16 public immutable platformBps;
    address public constant HOLDERS = address(1);
    IZap public constant ZAP = IZap(0x8D92c4691A737840C7555Fc00FbbB84df5190490);
    uint256 private constant FLOOR = 1e6; // the least of a token a composite's first share may hold

    struct Coin {
        ILaunchFactory.Params params;   // recipients and shares are written here, from `split`
        ILaunchFactory.Choice choice;
        PoolKey[] quotePath;            // HYPE to the pair, empty for HYPE
        uint256 firstBuyHype;           // HYPE spent on the first buy
        uint16 toBasketBps;             // how much of the first buy goes into the basket
        uint16[4] split;                // creator, holders, burn, floor: they sum to 10,000 before Posy's part
    }
    /// With `routes` the token is another basket whose shares are made here, `minOut` of them exactly, from what it holds: one
    /// route for each of its tokens. Without, it is bought along `path`.
    struct Leg { address token; PoolKey[] path; uint256 hype; uint256 minOut; bool claim; PoolKey[][] routes; }
    /// `fee`: HYPE for each new share. `toHolders`: how much of it feeds the shares. `cap`: most shares ever, 0 for no limit.
    struct Rule { bool on; uint256 fee; uint16 toHolders; uint256 cap; uint64 opensAt; }
    struct Basket {
        string name; string symbol; Leg[] legs;
        uint256 shares;      // shares to make
        uint256 minShares;   // fewer than this and nothing happens
        uint256 poolHype;    // HYPE locked in the basket's pool, with shares worth as much
        Rule rule;           // the rules leg, if the creator wants one
        uint8 skip;          // composite numbers to use up first, when somebody has tampered with the next address
    }
    struct Work { uint256 k; address[] token; uint256[] units; uint256[] got; uint256[] worth; bool[] claim; }

    event Launched(address indexed creator, address indexed coin, address indexed basket, bytes32 poolId, uint256 shares, uint256 poolHype, address rules);
    error BadSplit();
    error BadLeg(uint256 i);
    error NoPath(address token);
    error TooLittle(address token, uint256 got, uint256 min);
    error NeedMoreHype(uint256 sent, uint256 need);
    error TooFewShares(uint256 made, uint256 min);
    error Empty();
    error NoPool(bytes32 id);

    constructor(IPM _pm, ILaunchFactory _lf, ICompositeFactory _cf, address _w, address _p, uint16 _bps) {
        require(_p != address(0) && _bps > 0 && _bps <= 2000); // never zero: a coin that only burns still needs two fee slots
        pm = _pm; launchpad = _lf; composites = _cf; wrapped = _w; platform = _p; platformBps = _bps;
        locker = new BasketLocker(_pm, _p, _bps); works = new Works(_pm);
        book = new Rulebook(address(_cf), _w, _p, _bps);
    }
    receive() external payable {}

    /// Either part may be left out: no symbol, no coin; no legs and nothing to the basket, no basket.
    function launch(Coin calldata c, Basket calldata b) external payable lock returns (address coin, address basket) {
        bytes32 id; uint256 mine;
        bool hasCoin = bytes(c.params.symbol).length != 0;
        bool hasBasket = bytes(b.symbol).length != 0;
        if (!hasCoin && !hasBasket) revert Empty();
        uint256 need;
        if (hasCoin) need = launchpad.launchFee() + c.firstBuyHype;
        if (hasBasket) { need += b.poolHype + uint256(b.skip) * FLOOR; for (uint256 i; i < b.legs.length; ++i) need += b.legs[i].hype; }
        if (msg.value < need) revert NeedMoreHype(msg.value, need);
        if (hasCoin) {
            (coin, id) = _coin(c);
            mine = _bal(coin);
        }
        uint256 shares; address rules;
        if (hasBasket) (basket, shares, rules) = _basket(c, b, coin, id, coin == address(0) ? 0 : mine * c.toBasketBps / 10000);
        // Register the buyback and the floor, with the prices they start counting from. A floor needs the basket's pool to
        // buy shares in, and fees in HYPE to buy them with.
        if (hasCoin) {
            uint256 job = uint256(c.split[2]) + c.split[3];
            if (c.split[3] > 0 && (!hasBasket || b.poolHype == 0 || c.choice.quote != address(0))) revert BadSplit();
            if (_has(job)) works.watch(coin, basket, uint16(uint256(c.split[3]) * 10000 / job));
        }
        if (hasCoin) _send(coin, msg.sender, _bal(coin));
        emit Launched(msg.sender, coin, basket, id, shares, hasBasket ? b.poolHype : 0, rules);
        _send(address(0), msg.sender, address(this).balance);
    }

    function _coin(Coin calldata c) private returns (address token, bytes32 id) {
        ILaunchFactory.Params memory p = c.params;
        if (uint256(c.split[0]) + c.split[1] + c.split[2] + c.split[3] != 10000) revert BadSplit();
        (p.feeRecipients, p.feeShares) = _route(c.split);
        p.salt = keccak256(abi.encode(msg.sender, p.salt)); // nobody can take another launcher's address
        uint256 fee = launchpad.launchFee();
        address q = c.choice.quote;
        uint256 value = fee;
        if (q == address(0)) { p.firstBuyAmount = c.firstBuyHype; value += c.firstBuyHype; }
        else if (c.firstBuyHype > 0) {
            (uint256 spent, uint256 worth) = _buy(c.quotePath, q, c.firstBuyHype);
            p.firstBuyAmount = spent; assembly { tstore(1, spent) tstore(2, worth) }
            _approve(q, address(launchpad), p.firstBuyAmount);
        } else p.firstBuyAmount = 0;
        (token, id) = launchpad.launchWith{value: value}(p, c.choice);
    }
    /// Whether a share is large enough to be given a slot after Posy's part.
    function _has(uint256 share) private view returns (bool) { return share * (10000 - platformBps) >= 10000; }
    /// The creator's own choice, scaled to leave Posy's part. Empty slots are dropped.
    function _route(uint16[4] calldata s) private view returns (address[] memory r, uint16[] memory w) {
        address[4] memory a = [msg.sender, HOLDERS, address(works), platform];
        uint16[4] memory v; uint256 n; uint256 rest = 10000 - platformBps; uint256 used;
        for (uint256 i; i < 3; ++i) { v[i] = uint16((uint256(s[i]) + (i == 2 ? s[3] : 0)) * rest / 10000); used += v[i]; }
        v[3] = uint16(10000 - used);
        if (platform == msg.sender) { v[0] += v[3]; v[3] = 0; } // Posy's own launches: one slot, since a splitter takes no wallet twice
        for (uint256 i; i < 4; ++i) if (v[i] != 0) ++n;
        r = new address[](n); w = new uint16[](n); n = 0;
        for (uint256 i; i < 4; ++i) if (v[i] != 0) { r[n] = a[i]; w[n++] = v[i]; }
    }

    function _basket(Coin calldata c, Basket calldata b, address coin, bytes32 id, uint256 coinIn) private returns (address basket, uint256 made, address rules) {
        Work memory w;
        w.k = b.legs.length + (coinIn > 0 ? 1 : 0) + (b.rule.on ? 1 : 0);
        if (b.legs.length + coinIn == 0 || b.shares < 1e18) revert Empty();
        w.token = new address[](w.k); w.units = new uint256[](w.k); w.got = new uint256[](w.k); w.worth = new uint256[](w.k); w.claim = new bool[](w.k);
        // Read before anything else is bought: getting the other tokens runs strangers' code, which could push the coin's price.
        uint256 coinWorth = coinIn > 0 ? _worth(c, coin, id, coinIn) : 0;
        for (uint256 i; i < b.legs.length; ++i) {
            Leg calldata l = b.legs[i];
            (uint256 got, uint256 worth) = _get(l, i, coin);
            _put(w, i, l.token, got, worth, l.claim, b.shares);
        }
        // Always marked as paying its holders, even when nothing goes there today: Montra's index calls an unmarked launch
        // stranded, and a fee slot handed to the holders later would otherwise never reach the basket.
        if (coinIn > 0) _put(w, b.legs.length, coin, coinIn, coinWorth, true, b.shares);
        if (b.rule.on) { // worth nothing, one unit a share
            rules = book.make(msg.sender, b.rule.fee, b.rule.toHolders, b.rule.cap, b.rule.opensAt, b.shares);
            _put(w, w.k - 1, rules, b.shares, 0, true, b.shares);
        }
        basket = _create(b, w);
        made = _bal(basket);
        if (made < b.minShares) revert TooFewShares(made, b.minShares);
        if (b.poolHype > 0) {
            // What a share really holds, not what was planned: tokens can be sent to a basket's address before it exists.
            uint256 value; uint256[] memory per = IComposite(basket).previewMint(1e18);
            for (uint256 i; i < w.k; ++i) value += FullMath.mulDiv(w.worth[i], per[i], w.got[i]);
            _approve(basket, address(locker), made);
            locker.open{value: b.poolHype}(basket, msg.sender, made, value, address(this));
        }
        _send(basket, msg.sender, _bal(basket));
        for (uint256 i; i < w.k; ++i) if (w.token[i] != coin && w.token[i] != rules) _send(w.token[i], msg.sender, _bal(w.token[i]));
    }
    /// Keeps the list in rising address order, as the composite factory wants it.
    function _put(Work memory w, uint256 n, address t, uint256 got, uint256 worth, bool claim, uint256 shares) private pure {
        uint256 j = n;
        for (; j > 0 && t < w.token[j - 1]; --j) {
            w.token[j] = w.token[j - 1]; w.units[j] = w.units[j - 1]; w.got[j] = w.got[j - 1]; w.worth[j] = w.worth[j - 1]; w.claim[j] = w.claim[j - 1];
        }
        w.token[j] = t; w.units[j] = FullMath.mulDiv(got, 1e18, shares); w.got[j] = got; w.worth[j] = worth; w.claim[j] = claim;
    }
    /// What `amount` of a pool's token is worth in its other token, at the pool's price now. `second`: the amount is of currency1.
    function _at(bytes32 id, uint256 amount, bool second) private view returns (uint256) {
        uint256 p = uint160(uint256(pm.extsload(keccak256(abi.encode(id, uint256(6))))));
        if (p == 0) revert NoPool(id); // a price that cannot be read must stop the launch, not count as nothing
        return second ? FullMath.mulDiv(FullMath.mulDiv(amount, 1 << 96, p), 1 << 96, p) : FullMath.mulDiv(FullMath.mulDiv(amount, p, 1 << 96), p, 1 << 96);
    }
    /// The coin's part in HYPE at the price its pool stands at after the first buy, which is what the next buyer pays.
    function _worth(Coin calldata c, address coin, bytes32 id, uint256 amount) private view returns (uint256 v) {
        v = _at(id, amount, c.choice.quote < coin);
        if (c.choice.quote != address(0)) { uint256 spent; uint256 worth; assembly { spent := tload(1) worth := tload(2) } v = FullMath.mulDiv(v, worth, spent); }
    }
    function _create(Basket calldata b, Work memory w) private returns (address basket) {
        uint256 mask;
        if (b.skip > 0) _skip(b.skip);
        for (uint256 i; i < w.k; ++i) { if (w.claim[i]) mask |= 1 << i; _approve(w.token[i], address(composites), w.units[i]); }
        basket = composites.create(b.name, b.symbol, w.token, w.units, mask);
        if (b.shares <= 1e18) return basket;
        // A mint collects waiting rewards first, which can change what a share holds; collect them before asking.
        if (mask != 0) IComposite(basket).harvest(mask);
        uint256 want = b.shares - 1e18; uint256 more = want;
        uint256[] memory need = IComposite(basket).previewMint(want);
        for (uint256 i; i < w.k; ++i) {
            uint256 h = _bal(w.token[i]);
            if (need[i] > h) { uint256 fit = FullMath.mulDiv(want, h, need[i]); if (fit < more) more = fit; }
        }
        if (more == 0) return basket;
        need = IComposite(basket).previewMint(more);
        for (uint256 i; i < w.k; ++i) _approve(w.token[i], basket, need[i]);
        IComposite(basket).mint(more, address(this), need);
        for (uint256 i; i < w.k; ++i) _approve(w.token[i], basket, 0);
    }
    /// The next composite's address is known to everyone, so it can be tampered with. Using a number up moves past it.
    function _skip(uint256 n) private {
        address[] memory a = new address[](1); uint256[] memory u = new uint256[](1); a[0] = wrapped; u[0] = FLOOR;
        IWrapped(wrapped).deposit{value: n * FLOOR}();
        for (uint256 i; i < n; ++i) {
            _approve(wrapped, address(composites), FLOOR);
            address x = composites.create("Skipped", "SKIPPED", a, u, 0);
            _send(x, address(0xdEaD), _bal(x));
        }
    }

    /// One token, however it is to be had.
    function _get(Leg calldata l, uint256 i, address coin) private returns (uint256 got, uint256 worth) {
        if (l.token == address(0) || l.token == coin) revert BadLeg(i);
        if (l.token == wrapped) { IWrapped(wrapped).deposit{value: l.hype}(); got = worth = l.hype; }
        else if (l.routes.length != 0) (got, worth) = _make(l);
        else (got, worth) = _buy(l.path, l.token, l.hype);
        if (got < l.minOut || got == 0) revert TooLittle(l.token, got, l.minOut);
    }
    /// Buys along the path. `worth` is what came back at the pools' prices after the buy: a fee paid on the way, such as a
    /// new coin's 99% opening fee, is money gone and must never count as part of what a share holds.
    function _buy(PoolKey[] calldata path, address want, uint256 hype) private returns (uint256 got, uint256 worth) {
        uint256 b = _bal(want);
        if (path.length == 0) revert NoPath(want);
        worth = abi.decode(pm.unlock(abi.encode(path, want, hype)), (uint256));
        if (worth > hype) worth = hype; // a pool laid with a cliff can show any price after a buy; nothing is worth more than was paid
        got = _bal(want) - b;
    }
    function unlockCallback(bytes calldata d) external returns (bytes memory) {
        if (msg.sender != address(pm)) revert Unauthorized();
        (PoolKey[] memory path, address want, uint256 amt) = abi.decode(d, (PoolKey[], address, uint256));
        address cur; uint256 hype = amt;
        for (uint256 i; i < path.length; ++i) {
            PoolKey memory k = path[i];
            bool z = k.currency0 == cur;
            if (!z && k.currency1 != cur) revert BadLeg(i);
            int256 delta = pm.swap(k, SwapParams(z, -int256(amt), z ? MIN_LIMIT : MAX_LIMIT), "");
            int256 dIn = z ? delta >> 128 : int256(int128(delta));
            int256 dOut = z ? int256(int128(delta)) : delta >> 128;
            if (dIn != -int256(amt) || dOut <= 0) revert TooLittle(want, 0, amt); // a pool that cannot fill it all
            amt = uint256(dOut); cur = z ? k.currency1 : k.currency0;
        }
        if (cur != want) revert BadLeg(path.length);
        _pay(pm, address(0), hype);
        pm.take(want, address(this), amt);
        return abi.encode(_back(path, cur, amt));
    }
    /// What `amt` of a token is worth in HYPE, walking its path back at the pools' prices now.
    function _back(PoolKey[] memory path, address cur, uint256 amt) private view returns (uint256) {
        for (uint256 i = path.length; i > 0; --i) {
            bool second = path[i - 1].currency1 == cur;
            amt = _at(keccak256(abi.encode(path[i - 1])), amt, second);
            cur = second ? path[i - 1].currency0 : path[i - 1].currency1;
        }
        return amt;
    }
    /// Makes shares of another basket. What is not needed of the HYPE comes back here and goes home with the rest. The shares
    /// count for what they hold at the pools' prices, never for more than was paid. A rules leg inside counts for nothing.
    function _make(Leg calldata l) private returns (uint256 got, uint256 worth) {
        uint256 b = _bal(l.token); uint256 h = address(this).balance;
        uint256[] memory most = new uint256[](l.routes.length);
        for (uint256 i; i < most.length; ++i) most[i] = l.hype;
        ZAP.zapIn{value: l.hype}(IZap.Buy(l.token, l.minOut, l.routes, most, address(this), block.timestamp));
        got = _bal(l.token) - b;
        address[] memory a = IComposite(l.token).assets(); uint256[] memory per = IComposite(l.token).previewRedeem(got);
        for (uint256 i; i < a.length; ++i) worth += a[i] == wrapped ? per[i] : l.routes[i].length == 0 || book.isGhost(a[i]) ? 0 : _back(l.routes[i], a[i], per[i]);
        h -= address(this).balance; if (worth > h) worth = h;
    }
}
