// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./Base.sol";
import {Coin} from "./Coin.sol";
import {Door} from "./Door.sol";
import {PosyLauncher} from "./PosyLauncher.sol";
import {TickMath} from "./lib/TickMath.sol";
import {FullMath} from "./lib/FullMath.sol";

interface IZapOut { struct Sell { address composite; uint256 shares; uint256 skipMask; uint256[] minAssets; PoolKey[][] routes; uint256[] minOut; address to; uint256 deadline; } function zapOut(Sell calldata s) external returns (uint256[] memory, uint256[] memory); }

/// @notice One coin, one market, against many tokens at once. The other side of the coin's only market is a Montra composite
///         that holds them all, so the coin has one price and one market cap, and both follow every token inside.
/// @dev The coin's whole supply is laid in the market at launch and can never be taken out. Fees paid in the composite go to
///      the creator, less 0.4% of the trade for the platform; fees paid in the coin are burned. No owner.
contract One is Base {
    int24 public constant SPACING = 200;
    int24 public constant REACH = 200000; // the market covers prices from the opening to 485 million times it
    IPM public immutable pm;
    PosyLauncher public immutable maker;
    ICompositeFactory public immutable composites;
    address public immutable master; // the program every coin runs
    Door public immutable door; // the way in for other sites and routers; it leads to the same market
    address public nextPlatform;
    address public platform; // where Posy's part goes; whoever it is can hand it on, and nothing else
    uint256 public constant PLATFORM_PIPS = 4000; // 0.4% of every buy, out of the coin's own fee, whatever that is
    IZap public constant ZAP = IZap(0x8D92c4691A737840C7555Fc00FbbB84df5190490);

    struct Market { address pair; address owner; uint24 fee; int24 lower; uint128 liquidity; }
    mapping(address coin => Market) public markets;
    mapping(address who => mapping(address currency => uint256)) public owed;

    struct Launch {
        string name; string symbol; string uri; uint256 supply; bytes32 salt; uint24 fee;
        uint256 opening;   // what the whole supply is worth at the start, in composite shares
        uint256 minCoins;  // the first buy gets at least this
        address pair;      // a composite that exists already; zero to make `basket`
        uint256 shares;    // of an existing one: how many to make for the first buy
        PoolKey[][] routes; // from HYPE to each token the composite holds, in its order; with none, the coin gets no door
    }
    event Launched(address indexed coin, address indexed pair, address indexed creator, bytes32 poolId, uint24 fee, uint256 supply, uint256 opening, uint256 firstShares, uint256 firstCoins);
    event Bought(address indexed coin, address indexed who, uint256 hype, uint256 shares, uint256 coins);
    event Sold(address indexed coin, address indexed who, uint256 coins, uint256 shares, uint256 hype);
    event Collected(address indexed coin, uint256 shares, uint256 burned);
    event OwnerMoved(address indexed coin, address indexed from, address indexed to);
    event PlatformMoved(address indexed from, address indexed to);
    event Claimed(address indexed who, address indexed currency, address to, uint256 amount);
    error BadLaunch(); error CoinPoolTaken(); error NoMarket(); error TooLittle(uint256 got, uint256 min); error Partial(); error Expired();

    /// `_salt` puts the door at an address Uniswap reads its rights from; a wrong one stops the deployment.
    constructor(IPM _pm, PosyLauncher _m, address _p, bytes32 _salt) { require(_p != address(0)); pm = _pm; maker = _m; composites = _m.composites(); platform = _p; door = new Door{salt: _salt}(_pm, _m.wrapped()); master = address(new Coin()); }
    receive() external payable {}

    function keyOf(address coin) public view returns (PoolKey memory) { Market memory m = markets[coin]; if (m.pair == address(0)) revert NoMarket(); return _key(coin, m.pair, m.fee); }
    function _key(address a, address b, uint24 fee) private pure returns (PoolKey memory) { return a < b ? PoolKey(a, b, fee, SPACING, address(0)) : PoolKey(b, a, fee, SPACING, address(0)); }

    /// The composite, the coin, its market and the first buy, all or nothing.
    function launch(Launch calldata l, PosyLauncher.Basket calldata basket) external payable lock returns (address coin, address pair, uint256 out) {
        if (bytes(l.symbol).length == 0 || l.supply < 1e24 || l.supply > 1e33 || l.opening < 1e15 || l.fee < 10000 || l.fee > 100000) revert BadLaunch();
        uint256 h0 = address(this).balance - msg.value; uint256 got;
        if (l.pair == address(0)) {
            // One market for the coin. The composite gets a pool of its own against HYPE: with money in it, locked, if the creator
            // wants, whose fees are handed to them below; otherwise an empty one that anybody can fill. No rules, whose fees would come here and whose limit would
            // stop the buying. And only tokens a pool sells: with any other, nobody could buy or sell for HYPE later.
            if (basket.rule.on) revert BadLaunch();
            uint256[] memory had = new uint256[](basket.legs.length);
            for (uint256 i; i < had.length; ++i) { if (basket.legs[i].routes.length != 0) revert BadLaunch(); had[i] = _bal(basket.legs[i].token); }
            PosyLauncher.Coin memory none;
            (, pair) = maker.launch{value: msg.value}(none, basket);
            if (basket.poolHype != 0) maker.locker().moveCreator(pair, msg.sender);
            got = _bal(pair);
            for (uint256 i; i < had.length; ++i) { uint256 b = _bal(basket.legs[i].token); if (b > had[i]) _send(basket.legs[i].token, msg.sender, b - had[i]); }
        } else {
            pair = l.pair; if (!composites.isComposite(pair)) revert BadLaunch();
            address[] memory a = IComposite(pair).assets(); for (uint256 i; i < a.length; ++i) if (maker.book().isGhost(a[i])) revert BadLaunch(); // a limit on its shares would stop the buying
            got = _shares(pair, l.shares, l.routes, msg.value);
        }
        coin = _copy(keccak256(abi.encode(msg.sender, l.salt))); Coin(coin).start(l.name, l.symbol, l.uri, l.supply, msg.sender);
        bytes32 id = _lay(coin, pair, l);
        out = _swap(coin, pair, true, got); // the dust that rounding left out of the market gives the door its price tag, or burns
        if (out < l.minCoins) revert TooLittle(out, l.minCoins);
        _send(coin, msg.sender, out);
        if (l.routes.length != 0) { uint256 v = address(this).balance - h0; if (v > 1e10) v = 1e10; _send(coin, address(door), _bal(coin)); door.open{value: v}(coin, pair, l.fee, l.routes); if (l.pair == address(0) && basket.poolHype == 0) try door.level(coin, 0) {} catch {} }
        else Coin(coin).burn(_bal(coin));
        emit Launched(coin, pair, msg.sender, id, l.fee, l.supply, l.opening, got, out);
        _send(address(0), msg.sender, address(this).balance - h0);
    }
    /// A new coin: the smallest contract that can be, which runs the one program every coin runs.
    function _copy(bytes32 salt) private returns (address c) {
        address m = master;
        assembly {
            mstore(0, or(shr(232, shl(96, m)), 0x3d602d80600a3d3981f3363d3d373d3d3d363d73000000)) mstore(32, or(shl(120, m), 0x5af43d82803e903d91602b57fd5bf3))
            c := create2(0, 9, 55, salt)
        }
        if (c == address(0)) revert BadLaunch();
    }
    function _lay(address coin, address pair, Launch calldata l) private returns (bytes32) {
        PoolKey memory k = _key(coin, pair, l.fee); bool z = coin < pair;
        (uint256 a0, uint256 a1) = z ? (l.supply, l.opening) : (l.opening, l.supply);
        int24 t = TickMath.getTickAtSqrtPrice(_price(a0, a1)); t = (t / SPACING) * SPACING;
        int24 lower = z ? t : t - REACH;
        if (lower < -887200 || lower + REACH > 887200) revert BadLaunch();
        try pm.initialize(k, TickMath.getSqrtPriceAtTick(t)) {} catch { revert CoinPoolTaken(); }
        uint160 a = TickMath.getSqrtPriceAtTick(lower); uint160 b = TickMath.getSqrtPriceAtTick(lower + REACH);
        uint256 liq = z ? FullMath.mulDiv(FullMath.mulDiv(l.supply, a, 1 << 96), b, b - a) : FullMath.mulDiv(l.supply, 1 << 96, b - a);
        if (liq > type(uint128).max) revert BadLaunch();
        liq -= liq / 1e9 + 1;
        markets[coin] = Market(pair, msg.sender, l.fee, lower, uint128(liq));
        pm.unlock(abi.encode(uint8(1), coin, false, uint256(0)));
        return keccak256(abi.encode(k));
    }

    /// HYPE for coins or coins for HYPE, through the coin's HYPE pool, where everybody can see it: one signature, no allowance. The pool
    /// finds the way by itself (Door). For a buy the amount is the HYPE sent along.
    function trade(address coin, uint256 coins, uint256 min, address to, uint256 deadline) external payable lock returns (uint256 out) {
        _fine(to, deadline); if (markets[coin].pair == address(0)) revert NoMarket(); bool buying = msg.value != 0; if (buying == (coins != 0)) revert BadLaunch();
        if (!buying && !Coin(coin).transferFrom(msg.sender, address(this), coins)) revert TransferFailed(coin);
        out = abi.decode(pm.unlock(abi.encode(uint8(3), coin, buying, buying ? msg.value : coins)), (uint256));
        if (out < min) revert TooLittle(out, min); _send(buying ? coin : address(0), to, out);
    }
    /// HYPE in, coins out: buys everything the composite holds, makes its shares, buys the coin with them.
    function buy(address coin, uint256 shares, PoolKey[][] calldata routes, uint256 minCoins, address to, uint256 deadline) external payable lock returns (uint256 out) {
        _fine(to, deadline);
        Market memory m = markets[coin]; if (m.pair == address(0)) revert NoMarket();
        uint256 h0 = address(this).balance - msg.value; uint256 s = _shares(m.pair, shares, routes, msg.value);
        out = _swap(coin, m.pair, true, s); if (out < minCoins) revert TooLittle(out, minCoins);
        _send(coin, to, out); uint256 left = address(this).balance - h0;
        emit Bought(coin, to, msg.value - left, s, out); _send(address(0), msg.sender, left);
    }
    /// Coins in, HYPE out: sells for composite shares, takes them apart, sells what was inside. `skip` marks tokens to give up,
    /// for the day one of them cannot move any more.
    function sell(address coin, uint256 coins, PoolKey[][] calldata routes, uint256 skip, uint256 minHype, address to, uint256 deadline) external lock returns (uint256 out) {
        _fine(to, deadline); (address pair, uint256 s) = _give(coin, coins); out = _apart(pair, s, routes, skip, minHype, to);
        emit Sold(coin, msg.sender, coins, s, out);
    }
    /// Coins in, composite shares out. Always works, whatever happens to the tokens inside.
    function sellForShares(address coin, uint256 coins, uint256 minShares, address to, uint256 deadline) external lock returns (uint256 out) {
        _fine(to, deadline); address pair; (pair, out) = _give(coin, coins); if (out < minShares) revert TooLittle(out, minShares);
        _send(pair, to, out); emit Sold(coin, msg.sender, coins, out, 0);
    }
    function _give(address coin, uint256 coins) private returns (address pair, uint256 s) {
        pair = markets[coin].pair; if (pair == address(0)) revert NoMarket();
        if (!Coin(coin).transferFrom(msg.sender, address(this), coins)) revert TransferFailed(coin);
        s = _swap(coin, pair, false, coins);
    }
    function _fine(address to, uint256 deadline) private view { if (block.timestamp > deadline) revert Expired(); if (to == address(0)) revert Unauthorized(); }
    /// What a creator is owed in a composite, paid in HYPE.
    function claimHype(address coin, PoolKey[][] calldata routes, uint256 skip, uint256 minHype, address to, uint256 deadline) external returns (uint256 out) {
        _fine(to, deadline); collect(coin); out = _claimHype(markets[coin].pair, routes, skip, minHype, to);
    }
    function _claimHype(address pair, PoolKey[][] calldata routes, uint256 skip, uint256 minHype, address to) private lock returns (uint256 out) {
        uint256 s = owed[msg.sender][pair]; owed[msg.sender][pair] = 0; if (s > 0) out = _apart(pair, s, routes, skip, minHype, to);
        emit Claimed(msg.sender, address(0), to, out);
    }
    /// In two steps, so that a mistyped address cannot take the platform's part away for good.
    function movePlatform(address to) external { if (msg.sender != platform) revert Unauthorized(); nextPlatform = to; }
    function acceptPlatform() external { if (msg.sender != nextPlatform) revert Unauthorized(); emit PlatformMoved(platform, msg.sender); platform = msg.sender; nextPlatform = address(0); }
    /// The fees, and only those, can be handed to somebody else. The liquidity cannot.
    function moveOwner(address coin, address to) external { if (markets[coin].owner != msg.sender || to == address(0)) revert Unauthorized(); markets[coin].owner = to; emit OwnerMoved(coin, msg.sender, to); }
    /// Hands shares back and sells what was inside. Whatever comes back unsold goes to the same person: nothing stays here.
    function _apart(address pair, uint256 s, PoolKey[][] calldata routes, uint256 skip, uint256 minHype, address to) private returns (uint256 out) {
        address[] memory a = IComposite(pair).assets(); uint256[] memory none = new uint256[](a.length); uint256[] memory had = new uint256[](a.length);
        for (uint256 i; i < a.length; ++i) if (skip >> i & 1 == 0) had[i] = _bal(a[i]); // one given up is not even asked: it may not answer
        uint256 h0 = address(this).balance; _approve(pair, address(ZAP), s);
        IZapOut(address(ZAP)).zapOut(IZapOut.Sell(pair, s, skip, none, routes, none, address(this), block.timestamp));
        out = address(this).balance - h0; if (out < minHype) revert TooLittle(out, minHype);
        for (uint256 i; i < a.length; ++i) if (skip >> i & 1 == 0) { uint256 b = _bal(a[i]); if (b > had[i]) _send(a[i], to, b - had[i]); }
        _send(address(0), to, out);
    }
    function _shares(address pair, uint256 want, PoolKey[][] calldata routes, uint256 hype) private returns (uint256) {
        uint256 b = _bal(pair); uint256[] memory most = new uint256[](routes.length); for (uint256 i; i < most.length; ++i) most[i] = hype;
        ZAP.zapIn{value: hype}(IZap.Buy(pair, want, routes, most, address(this), block.timestamp)); return _bal(pair) - b;
    }

    /// Anyone may move a market's fees on: the composite's to the people they belong to, the coin's to the fire.
    function collect(address coin) public lock returns (uint256 shares, uint256 burned) {
        Market memory m = markets[coin]; if (m.pair == address(0)) revert NoMarket();
        uint256 p0 = _bal(m.pair); uint256 c0 = _bal(coin);
        pm.unlock(abi.encode(uint8(2), coin, false, uint256(0)));
        shares = _bal(m.pair) - p0; burned = _bal(coin) - c0; if (burned > 0) Coin(coin).burn(burned);
        uint256 cut = shares * PLATFORM_PIPS / m.fee; owed[platform][m.pair] += cut; owed[m.owner][m.pair] += shares - cut;
        emit Collected(coin, shares, burned);
    }
    function claim(address currency, address to) public lock returns (uint256 v) { if (to == address(0)) revert Unauthorized(); v = owed[msg.sender][currency]; owed[msg.sender][currency] = 0; _send(currency, to, v); emit Claimed(msg.sender, currency, to, v); }
    function claimMany(address[] calldata coins, address to) external { for (uint256 i; i < coins.length; ++i) { collect(coins[i]); claim(markets[coins[i]].pair, to); } }

    function _swap(address coin, address pair, bool buying, uint256 amount) private returns (uint256 out) {
        address want = buying ? coin : pair; uint256 b = _bal(want); pm.unlock(abi.encode(uint8(0), coin, buying, amount)); out = _bal(want) - b;
    }
    function unlockCallback(bytes calldata d) external returns (bytes memory) {
        if (msg.sender != address(pm)) revert Unauthorized();
        (uint8 op, address coin, bool buying, uint256 amount) = abi.decode(d, (uint8, address, bool, uint256));
        Market memory m = markets[coin]; PoolKey memory k = op == 3 ? door.keyOf(coin) : _key(coin, m.pair, m.fee); int256 delta;
        if (op == 0 || op == 3) {
            bool z = op == 3 ? buying : (coin < m.pair) != buying; delta = pm.swap(k, SwapParams(z, -int256(amount), z ? MIN_LIMIT : MAX_LIMIT), "");
            if ((z ? delta >> 128 : int256(int128(delta))) != -int256(amount)) revert Partial();
        } else (delta,) = pm.modifyLiquidity(k, ModifyParams(m.lower, m.lower + REACH, op == 1 ? int256(uint256(m.liquidity)) : int256(0), 0), "");
        int256 d0 = delta >> 128; int256 d1 = int128(delta);
        if (d0 < 0) _pay(pm, k.currency0, uint256(-d0));
        if (d1 < 0) _pay(pm, k.currency1, uint256(-d1));
        if (d0 > 0) pm.take(k.currency0, address(this), uint256(d0));
        if (d1 > 0) pm.take(k.currency1, address(this), uint256(d1));
        return abi.encode(d0 > 0 ? d0 : d1);
    }
    function _price(uint256 a0, uint256 a1) private pure returns (uint160) {
        uint256 s = a1 / a0 < 1 << 60 ? _sqrt(FullMath.mulDiv(a1, 1 << 192, a0)) : _sqrt(FullMath.mulDiv(a1, 1 << 128, a0)) << 32;
        if (s <= MIN_LIMIT || s >= MAX_LIMIT) revert BadLaunch(); return uint160(s);
    }
    function _sqrt(uint256 x) private pure returns (uint256 z) { if (x == 0) return 0; z = 1 << 128; if (x < z) z = x; uint256 y = (z + x / z) / 2; while (y < z) { z = y; y = (z + x / z) / 2; } }
}
