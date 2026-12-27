// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import {ILaunchFactory, ILaunchHook, IPM, PoolKey, ICompositeFactory, IComposite} from "../Base.sol";
import {FullMath} from "../lib/FullMath.sol";
import {TickMath} from "../lib/TickMath.sol";

/// The recipe Montra's factory launches by, and one line of its terms book, as Montra declares them.
struct Recipe {
    uint256 moduleSetId; address quote; uint256 baseSupply; int24 tickSpacing; int24 startTick; uint24 graduationTicks; uint24 lpLineTicks;
    uint24 totalFeePips; uint24 totalFeeMinPips; uint24 protocolFeePips; uint24 lpFeePips; uint24 earlyBuyFeeStartPips; uint32 earlyBuyFeeWindow;
    address liquidityPolicy; bool liquiditySealed; uint32 streamDuration; uint16 pushBountyBps; uint128 pushFloor; bool enabled; bool exists;
}
struct Line { uint16 menuId; int24 openTick; int24 centreTick; uint40 movedAt; uint8 status; uint8 railId; uint128 pushFloor; }
struct Menu { uint8 shapeId; uint64 supplyMinCoins; uint64 supplyMaxCoins; uint32 tierMask; uint32 windowMask; bool exists; }
struct Shape { address liquidityPolicy; bool liquiditySealed; uint32 streamDuration; uint16 pushBountyBps; int24 tickSpacing; uint32 moduleSetId; uint24 graduationTicks; uint24 lpLineTicks; bool exists; }
struct Tier { uint24 totalFeePips; uint24 totalFeeMinPips; uint24 protocolFeePips; uint24 lpFeePips; bool exists; }
struct Window { uint24 startPips; uint32 length; bool exists; }
struct Seed { int24 tickLower; int24 tickUpper; uint128 liquidity; }
struct Asset { bool enabled; bool exists; uint8 decimals; int24 defaultTickSpacing; string symbol; }

interface ITerms {
    function resolve(ILaunchFactory.Choice calldata c, uint256 supply, address creator, address[] calldata to) external view returns (Recipe memory);
    function preview(ILaunchFactory.Choice calldata c, uint256 supply, address creator, address[] calldata to) external view returns (Recipe memory, int24, Seed memory);
    function quote(address asset) external view returns (Line memory);
    function menuOf(address asset) external view returns (Line memory, Menu memory, Shape memory, Tier[] memory, uint8[] memory, Window[] memory, uint8[] memory, bool);
}
interface IQuotes { function isEnabled(address) external view returns (bool); function get(address) external view returns (Asset memory); function count() external view returns (uint256); function at(uint256) external view returns (address); function MIN_DECIMALS() external view returns (uint8); function MAX_DECIMALS() external view returns (uint8); }
interface IFactoryView { function moduleSetCount() external view returns (uint256); function getModuleSet(uint256) external view returns (address hook, address token, address splitter, bool exists); }
interface IHookView is ILaunchHook { function poolKey(bytes32) external view returns (PoolKey memory); }
interface ILaunched { function hook() external view returns (address); function poolId() external view returns (bytes32); }
interface ISymbol { function symbol() external view returns (string memory); }

/// @notice Lets a coin be launched on Montra, from Montra's own factory, against any composite: many tokens at once, one market.
///         It stands in front of Montra's two settings for pairs, the terms book and the quote registry. Everything they list
///         goes on exactly as they say. A composite they do not list is answered for here, with the terms HYPE has.
/// @dev Montra turns it on with `factory.setQuoteRegistry(this)` and `factory.setTerms(this)`, and off by setting the old ones
///      back. No owner, no storage, no money: it only answers questions. Listing a composite in Montra's own book overrides
///      this contract for it, so pausing or retiring one there still works.
contract AnyPair {
    ITerms public immutable book;
    IQuotes public immutable list;
    IFactoryView public immutable factory;
    ICompositeFactory public immutable composites;
    IPM public immutable pm;
    address public immutable wrapped;
    int24 private constant SPACING = 200;
    uint256 private constant DEPTH = 3; // composites inside composites

    error OpeningMoved(int24 current); // as Montra's book says it
    error NoPrice(address asset);

    constructor(ITerms _book, IQuotes _list, IFactoryView _factory, ICompositeFactory _composites, IPM _pm, address _wrapped) {
        book = _book; list = _list; factory = _factory; composites = _composites; pm = _pm; wrapped = _wrapped;
    }

    /// Whether this contract answers for it: one of Montra's composites that Montra's book has no line for.
    function open(address asset) public view returns (bool) { return asset != address(0) && _line(asset).status == 0 && !_listed(asset) && composites.isComposite(asset); } // Montra's own word first: a pair they list never waits for anything else
    function _listed(address asset) private view returns (bool) { try list.get(asset) returns (Asset memory a) { return a.exists; } catch { return false; } } // Montra's list refuses to speak of what it does not know

    // --- the quote registry
    function isEnabled(address asset) external view returns (bool) { return list.isEnabled(asset) || open(asset); }
    function get(address asset) external view returns (Asset memory a) { return open(asset) ? Asset(true, true, 18, SPACING, ISymbol(asset).symbol()) : list.get(asset); }

    function count() external view returns (uint256) { return list.count(); }
    function at(uint256 i) external view returns (address) { return list.at(i); }
    function MIN_DECIMALS() external view returns (uint8) { return list.MIN_DECIMALS(); }
    function MAX_DECIMALS() external view returns (uint8) { return list.MAX_DECIMALS(); }

    // --- the terms book
    /// The recipe of a launch. For a composite: HYPE's, with the composite as the pair and its own opening.
    function resolve(ILaunchFactory.Choice calldata c, uint256 supply, address creator, address[] calldata to) public view returns (Recipe memory r) {
        if (!open(c.quote)) return book.resolve(c, supply, creator, to);
        int24 t = openingOf(c.quote); int24 off = t - c.openTick;
        if (uint24(off < 0 ? -off : off) > c.slackTicks) revert OpeningMoved(t);
        r = book.resolve(_asHype(c), supply, creator, to); r.quote = c.quote; r.startTick = t; r.pushFloor = 0;
    }
    function preview(ILaunchFactory.Choice calldata c, uint256 supply, address creator, address[] calldata to) external view returns (Recipe memory r, int24 start, Seed memory s) {
        if (!open(c.quote)) return book.preview(c, supply, creator, to);
        r = resolve(c, supply, creator, to); ILaunchFactory.Choice memory h = _asHype(c);
        (, start, s) = book.preview(h, supply, creator, to); start = start - h.openTick + r.startTick; // a supply other than a billion moves both alike
        s.tickUpper = start; // the book draws every seed as if the pair sorted first: the coin lies below the opening tick, down to the end
        uint160 a = TickMath.getSqrtPriceAtTick(s.tickLower); uint160 b = TickMath.getSqrtPriceAtTick(s.tickUpper);
        s.liquidity = uint128(FullMath.mulDiv(supply == 0 ? 1e27 : supply, 1 << 96, b - a));
    }
    function quote(address asset) public view returns (Line memory l) {
        if (!open(asset)) return book.quote(asset);
        l = book.quote(address(0)); l.openTick = l.centreTick = openingOf(asset); l.movedAt = uint40(block.timestamp); l.pushFloor = 0;
    }
    function menuOf(address asset) external view returns (Line memory q, Menu memory m, Shape memory s, Tier[] memory t, uint8[] memory ti, Window[] memory w, uint8[] memory wi, bool plain) {
        if (!open(asset)) return book.menuOf(asset);
        (, m, s, t, ti, w, wi, plain) = book.menuOf(address(0)); q = quote(asset);
    }
    /// Everything else, the tables and their numbers, is the book's own answer. Nothing can be changed through here.
    fallback() external {
        address to = address(book);
        assembly {
            calldatacopy(0, 0, calldatasize())
            let ok := staticcall(gas(), to, 0, calldatasize(), 0, 0)
            returndatacopy(0, 0, returndatasize())
            switch ok case 0 { revert(0, returndatasize()) } default { return(0, returndatasize()) }
        }
    }

    // --- the opening
    /// The tick a coin opens at against this composite: the market cap Montra's own launches open at, counted in its shares.
    /// Nothing is guessed: Montra's book already says how much of each listed token that market cap is.
    function openingOf(address composite) public view returns (int24 t) {
        uint256 x = _coinsFor(composite, 0); // coins of a billion, at the opening, for one unit of it, times 2^96
        if (x >> 175 != 0) revert NoPrice(composite); uint160 root = uint160(_sqrt(x << 80) << 8); // the root of x / 2^96, times 2^96
        t = TickMath.getTickAtSqrtPrice(root); int24 r = t % SPACING; if (r < 0) r += SPACING; t -= r; if (r >= SPACING / 2) t += SPACING;
    }
    /// How many units of a new coin one unit of `asset` buys at Montra's opening price, times 2^96.
    function _coinsFor(address asset, uint256 depth) private view returns (uint256 x) {
        address a = asset == wrapped ? address(0) : asset; Line memory l = _line(a);
        if (l.status > 1) revert NoPrice(asset); // paused or retired by Montra: not through the back door either
        if (l.status == 1) { uint256 root = TickMath.getSqrtPriceAtTick(l.openTick); return FullMath.mulDiv(root, root, 1 << 96); }
        if (composites.isComposite(a)) {
            if (depth == DEPTH) revert NoPrice(a);
            address[] memory t = IComposite(a).assets(); uint256[] memory u = IComposite(a).previewRedeem(1e18);
            for (uint256 i; i < t.length; ++i) { if (u[i] == 0) revert NoPrice(t[i]); x += FullMath.mulDiv(u[i], _coinsFor(t[i], depth + 1), 1e18); } // a token that says nothing is there is hiding
            if (x == 0) revert NoPrice(a); return x;
        }
        return _launched(a, depth);
    }
    /// A coin launched on Montra is priced by its own pool, in what it is paired with.
    function _launched(address a, uint256 depth) private view returns (uint256) {
        if (depth > DEPTH) revert NoPrice(a);
        address h = _ask(a, ILaunched.hook.selector); bool known; for (uint256 i = factory.moduleSetCount(); i != 0 && !known; --i) { (address m,,,) = factory.getModuleSet(i - 1); known = m == h && h != address(0); }
        if (!known) revert NoPrice(a);
        PoolKey memory k = IHookView(h).poolKey(ILaunched(a).poolId()); if (k.currency0 != a && k.currency1 != a) revert NoPrice(a);
        uint256 root = uint160(uint256(pm.extsload(keccak256(abi.encode(keccak256(abi.encode(k)), uint256(6)))))); if (root == 0) revert NoPrice(a);
        bool first = k.currency0 == a; uint256 q = _coinsFor(first ? k.currency1 : k.currency0, depth + 1);
        return first ? FullMath.mulDiv(FullMath.mulDiv(q, root, 1 << 96), root, 1 << 96) : FullMath.mulDiv(FullMath.mulDiv(q, 1 << 96, root), 1 << 96, root);
    }
    function _line(address a) private view returns (Line memory l) { try book.quote(a) returns (Line memory x) { l = x; } catch {} }
    function _asHype(ILaunchFactory.Choice calldata c) private view returns (ILaunchFactory.Choice memory h) { h = c; h.quote = address(0); h.openTick = book.quote(address(0)).openTick; h.slackTicks = 0; }
    function _ask(address a, bytes4 f) private view returns (address x) { (bool ok, bytes memory r) = a.staticcall(abi.encodeWithSelector(f)); if (ok && r.length == 32) x = address(uint160(uint256(bytes32(r)))); }
    function _sqrt(uint256 x) private pure returns (uint256 z) { if (x == 0) return 0; uint256 y = x; z = 1; if (y >> 128 > 0) { y >>= 128; z <<= 64; } if (y >> 64 > 0) { y >>= 64; z <<= 32; } if (y >> 32 > 0) { y >>= 32; z <<= 16; } if (y >> 16 > 0) { y >>= 16; z <<= 8; } if (y >> 8 > 0) { y >>= 8; z <<= 4; } if (y >> 4 > 0) { y >>= 4; z <<= 2; } if (y >> 2 > 0) z <<= 1; for (uint256 i; i < 7; ++i) z = (z + x / z) >> 1; uint256 w = x / z; if (w < z) z = w; }
}
