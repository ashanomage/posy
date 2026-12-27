// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./Base.sol";
import {FullMath} from "./lib/FullMath.sol";
import {TickMath} from "./lib/TickMath.sol";

interface IBasket { function claimMask() external view returns (uint256); function redeem(uint256 shares, address to, uint256 skipMask, uint256[] calldata minOut) external returns (uint256[] memory); }

/// @notice A second way in and out of a one-market coin: a HYPE pool that any Uniswap v4 router can trade, Montra's own Swap
///         page included, and that keeps no price and no stock of its own. Every trade in it is carried out, inside the same
///         transaction, in the coin's one market: HYPE buys what the composite holds, that makes shares, the shares buy the coin.
/// @dev A hook that answers for its pool. A trade is first carried out in the coin's one market; then the pool is given, for the
///      length of that one swap, liquidity that trades exactly those amounts, and it is taken back when the swap is done. So the
///      pool's own record shows every trade as it was, to anybody who reads it, and nobody's money ever stays in it. Between
///      trades it holds a billionth of nothing, so that sites which look for a price and liquidity find some.
///      No owner. The routes are those of the launch and cannot be changed.
contract Door is Base {
    int24 private constant SPACING = 200;
    int24 private constant EDGE = 887200;
    int24 private constant STEP = 1; // the pool's own ticks: as fine as they come, so that a trade shows at its price
    uint128 private constant DUST = 1e4;
    /// before a pool is made, before liquidity is added, before and after a swap, and both may settle what rounding leaves
    uint160 public constant FLAGS = 1 << 13 | 1 << 11 | 1 << 7 | 1 << 6 | 1 << 3 | 1 << 2;
    IPM public immutable pm;
    address public immutable one;
    address public immutable wrapped;

    struct Way { address pair; uint24 fee; uint32 load; uint256 mask; uint256 kept; address routes; } // the routes are written down once, as code
    mapping(address coin => Way) private ways;

    event Opened(address indexed coin, address indexed pair, bytes32 poolId);
    event Traded(address indexed coin, bool buying, uint256 hype, uint256 shares, uint256 coins);
    error NotHere(); error Unfilled(); error TooDear(); error BadRoute(); error NotEmpty();

    constructor(IPM _pm, address _w) { if (uint160(address(this)) & 0x3fff != FLAGS) revert BadRoute(); pm = _pm; one = msg.sender; wrapped = _w; }
    receive() external payable {}
    modifier inside() { if (msg.sender != address(this)) revert Unauthorized(); _; }
    modifier byPool() { if (msg.sender != address(pm)) revert Unauthorized(); _; }

    function keyOf(address coin) public view returns (PoolKey memory) { return PoolKey(address(0), coin, ways[coin].fee, STEP, address(this)); }
    function wayOf(address coin) external view returns (address pair, uint24 fee, uint256 kept, PoolKey[][] memory routes) { Way storage w = ways[coin]; if (w.pair != address(0)) routes = _routes(w.routes); return (w.pair, w.fee, w.kept, routes); }

    /// Called by the launch, with the pools from HYPE to each token inside. A route that leads through this contract itself
    /// cannot work, since a hook is not asked about its own trades; such a coin simply has no door.
    function open(address coin, address pair, uint24 fee, PoolKey[][] calldata routes) external payable returns (bool) {
        if (msg.sender != one) revert Unauthorized();
        address[] memory a = IComposite(pair).assets(); if (a.length != routes.length) revert BadRoute();
        for (uint256 i; i < a.length; ++i) for (uint256 j; j < routes[i].length; ++j) if (routes[i][j].hooks == address(this)) return false;
        Way storage w = ways[coin]; w.pair = pair; w.fee = fee; w.load = 1e6; w.mask = IBasket(pair).claimMask(); w.kept = msg.value;
        for (uint256 i; i < a.length; ++i) {
            address cur; if (routes[i].length > 255) revert BadRoute();
            for (uint256 j; j < routes[i].length; ++j) { PoolKey calldata k = routes[i][j]; if (k.currency0 != cur && k.currency1 != cur) revert BadRoute(); cur = k.currency0 == cur ? k.currency1 : k.currency0; }
            if (a[i] == wrapped ? routes[i].length != 0 : cur != a[i]) revert BadRoute(); // wrapped HYPE needs no pool
            _approve(a[i], pair, type(uint256).max); // nothing is held between trades
        }
        w.routes = _write(routes); pm.initialize(keyOf(coin), _target(coin)); pm.unlock(abi.encode(coin, uint8(1), uint160(0), address(0), uint256(0)));
        emit Opened(coin, pair, keccak256(abi.encode(keyOf(coin)))); return true;
    }

    // Uniswap asks these first. Nobody else may make a pool with this door on it or put liquidity in one.
    function beforeInitialize(address, PoolKey calldata, uint160) external pure returns (bytes4) { revert NotHere(); }
    function beforeAddLiquidity(address, PoolKey calldata, ModifyParams calldata, bytes calldata) external pure returns (bytes4) { revert NotHere(); }

    /// HYPE in or coins in, any amount; coins out, an exact amount.
    function beforeSwap(address, PoolKey calldata k, SwapParams calldata p, bytes calldata) external byPool lock returns (bytes4, int256, uint24) {
        address coin = k.currency1; uint256 given; uint256 other; int256 d;
        if (p.amountSpecified < 0) {
            given = uint256(-p.amountSpecified); if (given >> 120 != 0) revert Unfilled();
            other = p.zeroForOne ? _buy(coin, given) : _sell(coin, given); if (other == 0) revert Unfilled();
            d = int256(given) << 128 | int256(uint256(uint128(-int128(uint128(other)))));
        } else {
            given = uint256(p.amountSpecified); if (!p.zeroForOne || given >> 120 != 0) revert NotHere();
            other = _buyExact(coin, given); d = -int256(given) << 128 | int256(other);
        }
        // the trade is done and paid for; now the pool itself is made to trade it. If it cannot, the amounts are handed over without it.
        (uint256 hype, uint256 coins) = p.zeroForOne == (p.amountSpecified < 0) ? (given, other) : (other, given);
        try this.show(coin, p.zeroForOne, p.amountSpecified > 0, hype, coins) { d = 0; } catch { assembly { tstore(1, 0) } }
        return (Door.beforeSwap.selector, d, 0);
    }
    /// Puts liquidity where the swap now coming runs through it: from a price that makes the two amounts come out right, to the price the
    /// coin really has after this trade. A trade so small that its fees outweigh what it moves is shown at the price that was paid.
    function show(address coin, bool buying, bool named, uint256 hype, uint256 coins) external inside {
        PoolKey memory k = keyOf(coin); (uint256 cur, uint256 cut) = _slot(k); if (cut != 0) revert NotHere(); // Uniswap's own fee, should there ever be one, is not ours to show
        if (buying) hype = FullMath.mulDiv(hype, 1e6 - k.fee, 1e6); else coins = FullMath.mulDiv(coins, 1e6 - k.fee, 1e6); // the pool counts its fee first
        uint256 p = FullMath.mulDiv(coins, 1 << 192, hype); uint256 r = _sqrt(p); uint256 now_ = _target(coin); uint256 from = p / now_;
        // ticks are a ten thousandth apart; prices count coins for a HYPE, so a buy takes them down
        if (buying ? from < r + r / 8000 : from > r - r / 8000) from = buying ? r + r / 8000 : r - r / 8000;
        // The shown price only has to jump when what is inside has moved since the last trade. A bargain, such as a small buy that is given what
        // a large one left over, must not look like a crash.
        if (buying ? cur < from - from / 1000 : cur > from + from / 1000) { from = cur > now_ - now_ / 60 && cur < now_ + now_ / 60 ? cur : r > now_ - now_ / 20 && r < now_ + now_ / 20 ? r : now_; if (from != cur) from = buying ? from + from / 8000 : from - from / 8000; }
        if (buying ? cur < from && cur > from - from / 1000 : cur > from && cur < from + from / 1000) from = cur; // a hair's breadth off is no reason to move the price first
        int24 t = TickMath.getTickAtSqrtPrice(uint160(from)); if (!buying) ++t; from = TickMath.getSqrtPriceAtTick(t); uint256 end = p / from;
        if (buying ? end > from - from / 16000 : end < from + from / 16000) end = buying ? from - from / 16000 : from + from / 16000;
        (int24 lo, int24 hi) = buying ? (TickMath.getTickAtSqrtPrice(uint160(end)) - 2, t) : (t, TickMath.getTickAtSqrtPrice(uint160(end)) + 3);
        uint256 gap = buying ? from - end : end - from; uint256 l = buying && !named ? FullMath.mulDiv(FullMath.mulDiv(hype, from, 1 << 96), end, gap) : FullMath.mulDiv(coins, 1 << 96, gap);
        if (l == 0 || l >> 106 != 0) revert Unfilled();
        if (buying ? cur < from : cur > from) _even(coin, pm.swap(k, SwapParams(!buying, -int256(1 << 100), uint160(from)), ""));
        pm.modifyLiquidity(k, ModifyParams(lo, hi, int256(l), 0), "");
        assembly { tstore(1, or(or(shl(152, and(lo, 0xffffff)), shl(128, and(hi, 0xffffff))), l)) }
    }
    /// Takes the liquidity back, and gives the trader the last few units that rounding left, so that both amounts are the market's, to a millionth of a millionth.
    function afterSwap(address, PoolKey calldata k, SwapParams calldata p, int256, bytes calldata) external byPool returns (bytes4, int128) {
        uint256 v; assembly { v := tload(1) tstore(1, 0) } if (v == 0) return (Door.afterSwap.selector, 0);
        pm.modifyLiquidity(k, ModifyParams(int24(uint24(v >> 152)), int24(uint24(v >> 128)), -int256(uint256(uint128(v))), 0), "");
        int256 h = _due(address(0)); int256 c = _due(k.currency1); bool hypeNamed = p.zeroForOne == (p.amountSpecified < 0); (int256 named, int256 rest) = hypeNamed ? (h, c) : (c, h);
        int256 most = hypeNamed ? int256(1e5) : int256(1e11); if (named > most || named < -most) revert Unfilled(); // stopped half way by a price limit
        _even(k.currency1, hypeNamed ? named << 128 : int256(uint256(uint128(int128(named)))));
        return (Door.afterSwap.selector, int128(-rest));
    }
    /// What the pool manager counts for this contract just now: owed to it above zero, by it below.
    function _due(address c) private view returns (int256 v) { return int256(uint256(pm.exttload(keccak256(abi.encode(address(this), c))))); }
    function _slot(PoolKey memory k) private view returns (uint160 at, uint256 cut) { uint256 s = uint256(pm.extsload(keccak256(abi.encode(keccak256(abi.encode(k)), uint256(6))))); return (uint160(s), uint24(s >> 184)); }

    /// The routes, packed: for each token the number of pools, and for each pool what comes out of it, its fee, spacing and hook.
    function _write(PoolKey[][] calldata r) private returns (address at) {
        bytes memory b = hex"00"; for (uint256 i; i < r.length; ++i) { b = abi.encodePacked(b, uint8(r[i].length)); address cur; for (uint256 j; j < r[i].length; ++j) { PoolKey calldata k = r[i][j]; cur = k.currency0 == cur ? k.currency1 : k.currency0; b = abi.encodePacked(b, cur, k.fee, k.tickSpacing, k.hooks); } }
        b = abi.encodePacked(hex"61", uint16(b.length), hex"80600a3d393df3", b); assembly { at := create(0, add(b, 32), mload(b)) } if (at == address(0)) revert BadRoute();
    }
    function _routes(address at) private view returns (PoolKey[][] memory r) {
        bytes memory b = at.code; uint256 n; uint256 x = 1; while (x < b.length) { x += 1 + uint256(uint8(b[x])) * 46; ++n; }
        r = new PoolKey[][](n); x = 1;
        for (uint256 i; i < n; ++i) { uint256 m = uint8(b[x++]); r[i] = new PoolKey[](m); address cur;
            for (uint256 j; j < m; ++j) { uint256 w; address h; assembly { w := mload(add(add(b, 32), x)) h := shr(96, mload(add(add(b, 58), x))) } x += 46; address to = address(uint160(w >> 96)); uint24 f = uint24(w >> 72); int24 s = int24(uint24(w >> 48));
                r[i][j] = cur < to ? PoolKey(cur, to, f, s, h) : PoolKey(to, cur, f, s, h); cur = to; } }
    }

    // --- buying
    /// Spends all of it: nine tenths, then the rest at the price that made. What a guess leaves over, a few parts in ten
    /// thousand, goes into the next buy of the same coin.
    function _buy(address coin, uint256 hype) private returns (uint256 out) {
        Way storage w = ways[coin]; PoolKey[][] memory r = _routes(w.routes); IComposite c = IComposite(w.pair); Buy memory b; b.left = w.kept;
        if (b.left > 0) { w.kept = 0; pm.sync(address(0)); pm.settle{value: b.left}(); }
        b.left += hype; if (w.mask != 0) c.harvest(w.mask);
        uint256 all = b.left; b.have = new uint256[](r.length); b.per = c.previewMint(1e18); b.price = _worth(r, b.per); b.load = w.load; b.aim = 9000;
        for (uint256 i; i < 8 && b.left > all / 2000; ++i) _more(c, r, b);
        if (b.total == 0 || b.left > all / 100) revert Unfilled();
        if (b.load != w.load) w.load = uint32(b.load);
        _mint(c, r, b.have, b.total); out = _market(coin, w, true, -int256(b.total));
        if (b.left > 0) { pm.take(address(0), address(this), b.left); w.kept = b.left; }
        emit Traded(coin, true, all - b.left, b.total, out);
    }
    /// `price`: HYPE a share is worth at the pools' prices. `load`: how much more than that a share has cost, fees and all, in
    /// millionths. `bend`: one over the shares that are left to buy, as a pool of constant product would have it.
    struct Buy { uint256 left; uint256 total; uint256 price; uint256 load; uint256 aim; uint256 bend; uint256[] have; uint256[] per; }
    function _more(IComposite c, PoolKey[][] memory r, Buy memory b) private {
        uint256 s = FullMath.mulDiv(FullMath.mulDiv(b.left, 1e18, b.price), 100 * b.aim, b.load);
        s = FullMath.mulDiv(s, 1e18, 1e18 + FullMath.mulDiv(b.bend, s, 1e18));
        if (s == 0) return;
        uint256[] memory want = c.previewMint(b.total + s); uint256[] memory more = new uint256[](r.length);
        for (uint256 j; j < more.length; ++j) more[j] = want[j] - b.have[j];
        try this.gather(r, more, b.left) returns (uint256 cost) {
            uint256 n = _worth(r, b.per); b.left -= cost; b.have = want; b.total += s;
            uint256 load = FullMath.mulDiv(FullMath.mulDiv(cost, 1e18, s), 1e6, _sqrt(b.price * n)); b.load = load < 1e6 ? 1e6 : load > 4e9 ? 4e9 : load;
            b.bend = n > b.price ? FullMath.mulDiv(_sqrt(FullMath.mulDiv(n, 1e36, b.price)) - 1e18, 1e18, s) : 0; b.price = n; if (b.aim == 9000 || b.total == s) b.aim = 9985;
        } catch { b.aim = b.total == 0 ? b.aim / 2 : b.aim * 7 / 8; }
    }
    function _buyExact(address coin, uint256 coins) private returns (uint256 hype) {
        Way storage w = ways[coin]; PoolKey[][] memory r = _routes(w.routes); IComposite c = IComposite(w.pair); if (w.mask != 0) c.harvest(w.mask);
        PoolKey memory k = _key(coin, w); bool z = k.currency0 != coin; int256 d = pm.swap(k, SwapParams(z, int256(coins), z ? MIN_LIMIT : MAX_LIMIT), "");
        if ((z ? int256(int128(d)) : d >> 128) != int256(coins)) revert Unfilled();
        uint256 s = uint256(-(z ? d >> 128 : int256(int128(d)))); uint256[] memory need = c.previewMint(s);
        hype = this.gather(r, need, type(uint128).max); _mint(c, r, need, s); _pay(pm, w.pair, s);
        emit Traded(coin, true, hype, s, coins);
    }
    /// Buys these exact amounts from their pools, or changes nothing when that costs more than `most`.
    function gather(PoolKey[][] calldata r, uint256[] calldata need, uint256 most) external inside returns (uint256 cost) {
        for (uint256 i; i < r.length; ++i) {
            uint256 v = need[i];
            for (uint256 j = r[i].length; j > 0 && v > 0; --j) {
                address want = _mid(r[i], j); PoolKey calldata k = r[i][j - 1]; bool z = k.currency1 == want;
                int256 d = pm.swap(k, SwapParams(z, int256(v), z ? MIN_LIMIT : MAX_LIMIT), "");
                if ((z ? int256(int128(d)) : d >> 128) != int256(v)) revert Unfilled();
                v = uint256(-(z ? d >> 128 : int256(int128(d))));
            }
            cost += v;
        }
        if (cost > most) revert TooDear();
    }
    function _mint(IComposite c, PoolKey[][] memory r, uint256[] memory have, uint256 shares) private {
        address[] memory a = c.assets();
        for (uint256 i; i < a.length; ++i) { if (r[i].length == 0) { pm.take(address(0), address(this), have[i]); IWrapped(wrapped).deposit{value: have[i]}(); } else pm.take(a[i], address(this), have[i]); }
        c.mint(shares, address(this), have);
    }

    // --- selling
    function _sell(address coin, uint256 coins) private returns (uint256 hype) {
        Way storage w = ways[coin]; PoolKey[][] memory r = _routes(w.routes); uint256 s = _market(coin, w, false, -int256(coins)); pm.take(w.pair, address(this), s);
        address[] memory a = IComposite(w.pair).assets(); uint256[] memory had = new uint256[](a.length); for (uint256 i; i < a.length; ++i) had[i] = _bal(a[i]);
        IBasket(w.pair).redeem(s, address(this), 0, new uint256[](a.length));
        for (uint256 i; i < a.length; ++i) {
            uint256 v = _bal(a[i]) - had[i]; if (v == 0) continue;
            if (r[i].length == 0) { IWrapped(wrapped).withdraw(v); pm.sync(address(0)); pm.settle{value: v}(); hype += v; continue; }
            pm.sync(a[i]); _send(a[i], address(pm), v); v = pm.settle(); address cur = a[i]; // a token may take a part on the way
            for (uint256 j = r[i].length; j > 0; --j) {
                PoolKey memory k = r[i][j - 1]; bool z = k.currency0 == cur; int256 d = pm.swap(k, SwapParams(z, -int256(v), z ? MIN_LIMIT : MAX_LIMIT), "");
                if ((z ? d >> 128 : int256(int128(d))) != -int256(v)) revert Unfilled();
                int256 got = z ? int256(int128(d)) : d >> 128; if (got < 0) revert Unfilled(); v = uint256(got); cur = z ? k.currency1 : k.currency0; if (v == 0) break;
            }
            hype += v;
        }
        emit Traded(coin, false, hype, s, coins);
    }

    // --- the coin's one market
    function _key(address coin, Way storage w) private view returns (PoolKey memory) { (address a, address b) = coin < w.pair ? (coin, w.pair) : (w.pair, coin); return PoolKey(a, b, w.fee, SPACING, address(0)); }
    function _market(address coin, Way storage w, bool buying, int256 amount) private returns (uint256) {
        PoolKey memory k = _key(coin, w); bool z = (k.currency0 == coin) != buying; int256 d = pm.swap(k, SwapParams(z, amount, z ? MIN_LIMIT : MAX_LIMIT), "");
        if ((z ? d >> 128 : int256(int128(d))) != amount) revert Unfilled();
        if (buying) _pay(pm, w.pair, uint256(-amount));
        return uint256(z ? int256(int128(d)) : d >> 128);
    }

    // --- the price the door shows
    /// Anyone may bring the shown price up to date, for example after the tokens inside have moved.
    function poke(address coin) external lock { if (ways[coin].pair == address(0)) revert NotHere(); pm.unlock(abi.encode(coin, uint8(0), uint160(0), address(0), uint256(0))); }
    /// The composite's own HYPE pool: opened at what a share is worth now, without any money in it, or brought back to that. An
    /// empty pool moves for nothing. Where somebody's liquidity is in the way the caller trades against it, with the HYPE sent
    /// along or at most `shares` of their own, never past the fair price; what is bought and what is left go to the caller.
    /// So whoever adds liquidity can do it at a fair price, whatever a stranger did to the pool before.
    function level(address coin, uint256 shares) external payable lock returns (uint160 at) {
        Way storage w = ways[coin]; if (w.pair == address(0)) revert NotHere();
        uint160 to = uint160(_sqrt(FullMath.mulDiv(1e18, 1 << 192, _worth(_routes(w.routes), IComposite(w.pair).previewMint(1e18))))); at = _now(_side(w.pair));
        if (at == 0) { pm.initialize(_side(w.pair), to); at = to; }
        else if (at != to) { uint256 h = abi.decode(pm.unlock(abi.encode(w.pair, uint8(2), to, msg.sender, to < at ? msg.value : shares)), (uint256)); at = _now(_side(w.pair)); _send(address(0), msg.sender, msg.value - h); return at; }
        _send(address(0), msg.sender, msg.value);
    }
    function _level(address pair, uint160 to, address who, uint256 most) private returns (uint256 spent) {
        PoolKey memory k = _side(pair); bool z = to < _now(k); int256 d = pm.swap(k, SwapParams(z, -int256(most == 0 ? 1 : most), to), ""); int256 h = d >> 128; int256 s = int128(d);
        if (most == 0 && d != 0) revert NotEmpty();
        if (h < 0) { spent = uint256(-h); pm.sync(address(0)); pm.settle{value: spent}(); } else if (h > 0) pm.take(address(0), who, uint256(h));
        if (s < 0) { pm.sync(pair); (bool ok, bytes memory r) = pair.call(abi.encodeWithSelector(0x23b872dd, who, address(pm), uint256(-s))); if (!ok || !abi.decode(r, (bool))) revert TransferFailed(pair); pm.settle(); } else if (s > 0) pm.take(pair, who, uint256(s));
    }
    function _now(PoolKey memory k) private view returns (uint160) { return uint160(uint256(pm.extsload(keccak256(abi.encode(keccak256(abi.encode(k)), uint256(6)))))); }
    function _side(address pair) private pure returns (PoolKey memory) { return PoolKey(address(0), pair, 10000, SPACING, address(0)); }
    function unlockCallback(bytes calldata b) external byPool returns (bytes memory) {
        (address coin, uint8 op, uint160 to, address who, uint256 most) = abi.decode(b, (address, uint8, uint160, address, uint256));
        if (op == 2) return abi.encode(_level(coin, to, who, most));
        if (op == 1) { (int256 d,) = pm.modifyLiquidity(keyOf(coin), ModifyParams(-EDGE, EDGE, int256(uint256(DUST)), 0), ""); _even(coin, d); } else this.mark(coin);
        return "";
    }
    function mark(address coin) external inside {
        PoolKey memory k = keyOf(coin); uint160 to = _target(coin); uint160 at = uint160(uint256(pm.extsload(keccak256(abi.encode(keccak256(abi.encode(k)), uint256(6))))));
        if (to != at) _even(coin, pm.swap(k, SwapParams(to < at, -int256(1 << 100), to), ""));
    }
    function _even(address coin, int256 d) private {
        int256 h = d >> 128; int256 c = int128(d); Way storage w = ways[coin];
        if (h < 0) { w.kept -= uint256(-h); pm.sync(address(0)); pm.settle{value: uint256(-h)}(); } else if (h > 0) { pm.take(address(0), address(this), uint256(h)); w.kept += uint256(h); }
        if (c < 0) _pay(pm, coin, uint256(-c)); else if (c > 0) pm.take(coin, address(this), uint256(c));
    }
    /// Coins for one HYPE, by the market's price and those of the tokens inside.
    function _target(address coin) private view returns (uint160) {
        Way storage w = ways[coin]; uint256 m = _worth(_routes(w.routes), IComposite(w.pair).previewMint(1e18));
        uint256 q = FullMath.mulDiv(_at(_key(coin, w), 1e18, coin < w.pair), 1e18, m); return uint160(_sqrt(FullMath.mulDiv(q, 1 << 192, 1e18)));
    }
    /// What these amounts are worth in HYPE at the pools' prices now.
    function _worth(PoolKey[][] memory r, uint256[] memory v) private view returns (uint256 sum) {
        for (uint256 i; i < r.length; ++i) {
            uint256 x = v[i]; address cur = _last(r[i]);
            for (uint256 j = r[i].length; j > 0; --j) { bool second = r[i][j - 1].currency1 == cur; x = _at(r[i][j - 1], x, second); cur = second ? r[i][j - 1].currency0 : r[i][j - 1].currency1; }
            sum += x;
        }
        if (sum == 0) revert Unfilled();
    }
    function _at(PoolKey memory k, uint256 amount, bool second) private view returns (uint256) {
        uint256 p = uint160(uint256(pm.extsload(keccak256(abi.encode(keccak256(abi.encode(k)), uint256(6)))))); if (p == 0) revert Unfilled();
        return second ? FullMath.mulDiv(FullMath.mulDiv(amount, 1 << 96, p), 1 << 96, p) : FullMath.mulDiv(FullMath.mulDiv(amount, p, 1 << 96), p, 1 << 96);
    }
    function _last(PoolKey[] memory p) private pure returns (address cur) { for (uint256 j; j < p.length; ++j) cur = p[j].currency0 == cur ? p[j].currency1 : p[j].currency0; }
    function _mid(PoolKey[] calldata p, uint256 n) private pure returns (address cur) { for (uint256 j; j < n; ++j) cur = p[j].currency0 == cur ? p[j].currency1 : p[j].currency0; }
    function _sqrt(uint256 x) private pure returns (uint256 z) { if (x == 0) return 0; z = 1 << 128; if (x < z) z = x; uint256 y = (z + x / z) / 2; while (y < z) { z = y; y = (z + x / z) / 2; } }
}
