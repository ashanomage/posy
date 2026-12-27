// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "../Base.sol";
import {PosyLauncher} from "../PosyLauncher.sol";
import {ITerms} from "./AnyPair.sol";

interface IZapOut { struct Sell { address composite; uint256 shares; uint256 skipMask; uint256[] minAssets; PoolKey[][] routes; uint256[] minOut; address to; uint256 deadline; } function zapOut(Sell calldata) external returns (uint256[] memory, uint256[] memory); }
interface IFactoryTerms is ILaunchFactory { function terms() external view returns (address); function moduleSetCount() external view returns (uint256); function getModuleSet(uint256) external view returns (address hook, address token, address splitter, bool exists); }
interface IHookKey { function poolKey(bytes32) external view returns (PoolKey memory); }

/// @notice One signature: makes a composite of many tokens and launches a coin against it from Montra's own factory. The coin is
///         a Montra launch like any other: Montra's token, hook, fee, locked liquidity and records.
///         It also buys and sells such coins for HYPE in one go: HYPE, what the composite holds, its shares, the coin.
/// @dev Holds nothing between calls and has no owner. Works once Montra's factory accepts the composite as a pair (AnyPair).
contract MontraLaunch is Base {
    IPM public immutable pm;
    PosyLauncher public immutable maker;
    IFactoryTerms public immutable factory;
    IZap public constant ZAP = IZap(0x8D92c4691A737840C7555Fc00FbbB84df5190490);
    address public constant HOLDERS = address(1);

    event Launched(address indexed coin, address indexed pair, address indexed creator, bytes32 poolId, uint256 shares, uint256 coins);
    event Bought(address indexed coin, address indexed to, uint256 hype, uint256 shares, uint256 coins);
    event Sold(address indexed coin, address indexed from, uint256 coins, uint256 shares, uint256 hype);
    error BadLaunch(); error TooLittle(uint256 got, uint256 min); error Expired(); error NotFromMontra();

    constructor(IPM _pm, PosyLauncher _maker) { pm = _pm; maker = _maker; factory = IFactoryTerms(address(_maker.launchpad())); }
    receive() external payable {}

    /// `p`: the coin, as Montra's factory takes it; its fee recipients must be named, since the factory would otherwise pay this
    /// contract. `c`: fee tier and anti-snipe window; the pair is filled in here. `b`: what goes into the new composite.
    /// `opening` is the tick shown to the launcher, or 0 to take what the book says now. All shares the basket makes go into the first buy.
    function launch(ILaunchFactory.Params calldata p, ILaunchFactory.Choice calldata c, PosyLauncher.Basket calldata b) external payable lock returns (address coin, address pair, uint256 out) {
        if (p.feeRecipients.length == 0 || b.rule.on || b.legs.length == 0) revert BadLaunch();
        uint256 h0 = address(this).balance - msg.value; uint256 fee = factory.launchFee(); uint256[] memory had = new uint256[](b.legs.length);
        for (uint256 i; i < had.length; ++i) { if (b.legs[i].routes.length != 0) revert BadLaunch(); had[i] = _bal(b.legs[i].token); }
        PosyLauncher.Coin memory none; if (msg.value < fee) revert BadLaunch();
        (, pair) = maker.launch{value: msg.value - fee}(none, b);
        if (b.poolHype != 0) maker.locker().moveCreator(pair, msg.sender);
        uint256 s = _bal(pair); ILaunchFactory.Params memory q = p; q.salt = keccak256(abi.encode(msg.sender, p.salt)); q.firstBuyAmount = s;
        ILaunchFactory.Choice memory d = c; d.quote = pair; if (d.openTick == 0) d.openTick = ITerms(factory.terms()).quote(pair).openTick;
        _approve(pair, address(factory), s); bytes32 id; (coin, id) = factory.launchWith{value: fee}(q, d);
        out = _bal(coin); _send(coin, msg.sender, out); _send(pair, msg.sender, _bal(pair));
        for (uint256 i; i < had.length; ++i) { uint256 x = _bal(b.legs[i].token); if (x > had[i]) _send(b.legs[i].token, msg.sender, x - had[i]); }
        emit Launched(coin, pair, msg.sender, id, s, out); _send(address(0), msg.sender, address(this).balance - h0);
    }

    /// HYPE in, coins out. `shares` is how many shares of the composite to make with it; what is not needed comes back.
    function buy(address coin, uint256 shares, PoolKey[][] calldata routes, uint256 minCoins, address to, uint256 deadline) external payable lock returns (uint256 out) {
        _fine(to, deadline); (PoolKey memory k, address pair) = keyOf(coin); uint256 h0 = address(this).balance - msg.value; uint256 b0 = _bal(pair);
        uint256[] memory most = new uint256[](routes.length); for (uint256 i; i < most.length; ++i) most[i] = msg.value;
        ZAP.zapIn{value: msg.value}(IZap.Buy(pair, shares, routes, most, address(this), block.timestamp)); uint256 s = _bal(pair) - b0;
        out = _swap(k, pair, coin, s); if (out < minCoins) revert TooLittle(out, minCoins); _send(coin, to, out);
        uint256 left = address(this).balance - h0; emit Bought(coin, to, msg.value - left, s, out); _send(address(0), msg.sender, left);
    }
    /// Coins in, HYPE out. Needs an allowance. `skip` marks tokens of the composite to give up, for the day one cannot move; what cannot be sold goes to `to` as it is.
    function sell(address coin, uint256 coins, PoolKey[][] calldata routes, uint256 skip, uint256 minHype, address to, uint256 deadline) external lock returns (uint256 out) {
        _fine(to, deadline); (PoolKey memory k, address pair) = keyOf(coin); uint256 c0 = _bal(coin); _pull(coin, coins);
        uint256 s = _swap(k, coin, pair, _bal(coin) - c0); address[] memory a = IComposite(pair).assets(); uint256[] memory none = new uint256[](a.length); uint256[] memory had = new uint256[](a.length);
        for (uint256 i; i < a.length; ++i) if (skip >> i & 1 == 0) had[i] = _bal(a[i]);
        uint256 h0 = address(this).balance; _approve(pair, address(ZAP), s); IZapOut(address(ZAP)).zapOut(IZapOut.Sell(pair, s, skip, none, routes, none, address(this), block.timestamp));
        out = address(this).balance - h0; if (out < minHype) revert TooLittle(out, minHype);
        for (uint256 i; i < a.length; ++i) if (skip >> i & 1 == 0) { uint256 x = _bal(a[i]); if (x > had[i]) _send(a[i], to, x - had[i]); }
        emit Sold(coin, msg.sender, coins, s, out); _send(address(0), to, out);
    }
    /// The coin's market on Montra, and what it is paired with. Only coins paired with a composite.
    function keyOf(address coin) public view returns (PoolKey memory k, address pair) {
        address h = ILaunchToken(coin).hook(); bool known; for (uint256 i = factory.moduleSetCount(); i != 0 && !known; --i) { (address m,,,) = factory.getModuleSet(i - 1); known = m == h; }
        if (!known || h == address(0)) revert NotFromMontra(); // a coin may say anything about itself
        k = IHookKey(h).poolKey(ILaunchToken(coin).poolId()); if (k.currency0 != coin && k.currency1 != coin) revert NotFromMontra();
        pair = k.currency0 == coin ? k.currency1 : k.currency0; if (!maker.composites().isComposite(pair)) revert NotFromMontra();
    }
    function _fine(address to, uint256 deadline) private view { if (block.timestamp > deadline) revert Expired(); if (to == address(0)) revert Unauthorized(); }
    function _pull(address c, uint256 v) private { (bool ok, bytes memory r) = c.call(abi.encodeWithSelector(0x23b872dd, msg.sender, address(this), v)); if (!ok || (r.length > 0 && !abi.decode(r, (bool)))) revert TransferFailed(c); }
    function _swap(PoolKey memory k, address from, address want, uint256 v) private returns (uint256) { uint256 b = _bal(want); pm.unlock(abi.encode(k, from, v)); return _bal(want) - b; }
    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        if (msg.sender != address(pm)) revert Unauthorized();
        (PoolKey memory k, address from, uint256 v) = abi.decode(data, (PoolKey, address, uint256)); bool z = from == k.currency0;
        int256 d = pm.swap(k, SwapParams(z, -int256(v), z ? MIN_LIMIT : MAX_LIMIT), ""); (int128 a0, int128 a1) = (int128(d >> 128), int128(d));
        _side(k.currency0, a0); _side(k.currency1, a1); return "";
    }
    function _side(address c, int128 v) private { if (v < 0) _pay(pm, c, uint128(-v)); else if (v > 0) pm.take(c, address(this), uint128(v)); }
}
