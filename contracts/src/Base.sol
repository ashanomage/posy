// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

struct PoolKey { address currency0; address currency1; uint24 fee; int24 tickSpacing; address hooks; }
struct SwapParams { bool zeroForOne; int256 amountSpecified; uint160 sqrtPriceLimitX96; }
struct ModifyParams { int24 tickLower; int24 tickUpper; int256 liquidityDelta; bytes32 salt; }

interface IPM {
    function unlock(bytes calldata) external returns (bytes memory);
    function initialize(PoolKey memory, uint160) external returns (int24);
    function swap(PoolKey memory, SwapParams memory, bytes calldata) external returns (int256);
    function modifyLiquidity(PoolKey memory, ModifyParams memory, bytes calldata) external returns (int256, int256);
    function sync(address) external;
    function settle() external payable returns (uint256);
    function take(address, address, uint256) external;
    function extsload(bytes32) external view returns (bytes32);
    function exttload(bytes32) external view returns (bytes32);
}
interface IERC20 {
    function balanceOf(address) external view returns (uint256);
    function totalSupply() external view returns (uint256);
}
interface IWrapped { function deposit() external payable; function withdraw(uint256) external; }
interface IComposite {
    function mint(uint256 shares, address to, uint256[] calldata maxIn) external returns (uint256[] memory);
    function previewMint(uint256 shares) external view returns (uint256[] memory);
    function harvest(uint256 mask) external;
    function assets() external view returns (address[] memory);
    function previewRedeem(uint256 shares) external view returns (uint256[] memory);
}
/// Montra's own contract for making a composite's shares from HYPE. It buys what a share holds and sends back what is left.
interface IZap {
    struct Buy { address composite; uint256 shares; PoolKey[][] routes; uint256[] maxSpend; address to; uint256 deadline; }
    function zapIn(Buy calldata b) external payable returns (uint256[] memory spent);
}
interface ICompositeFactory {
    function create(string calldata, string calldata, address[] calldata, uint256[] calldata, uint256) external returns (address);
    function isComposite(address) external view returns (bool);
}
interface ILaunchFactory {
    struct Socials { string telegram; string twitter; string discord; string website; string extra; }
    struct Profile { string logo; string description; Socials socials; }
    struct Permit { uint256 deadline; uint8 v; bytes32 r; bytes32 s; }
    struct Params {
        string name; string symbol; string metadataURI; Profile profile; uint256 configId; uint256 supply; bytes32 salt;
        address[] feeRecipients; uint16[] feeShares; uint256 firstBuyAmount; uint256 firstBuyMinOut; Permit permit;
    }
    struct Choice { address quote; uint8 epoch; uint8 shape; uint8 tier; uint8 window; int24 openTick; uint24 slackTicks; bytes32 ext; }
    function launchWith(Params calldata, Choice calldata) external payable returns (address token, bytes32 poolId);
    function launchFee() external view returns (uint256);
}
interface ILaunchHook {
    struct PoolConfig {
        uint24 totalFeePips; uint24 lpFeePips; uint24 protocolFeePips; bool exists; bool quoteIsCurrency0; bool liquiditySealed;
        bool seeded; bool feeLocked; uint40 earlyBuyFeeUntil; int24 graduationTick; int24 lpLineTick; uint8 stage;
        uint32 lpCrossedAt; uint16 lpHeldSeconds; uint24 totalFeeMinPips; uint24 totalFeeMaxPips; address liquidityPolicy;
        int24 seedTickLower; int24 seedTickUpper; uint24 earlyBuyFeeStartPips; uint32 earlyBuyFeeWindow; uint128 seedLiquidity; address recipient;
    }
    function recipientOf(bytes32) external view returns (address);
    function poolConfig(bytes32) external view returns (PoolConfig memory);
}
interface ISplitter {
    function distribute() external returns (uint256);
    function collect(address to, uint256 amount) external returns (uint256);
    function owed(address) external view returns (uint256);
    function quote() external view returns (address);
    function token() external view returns (address);
    function poolId() external view returns (bytes32);
}
interface ILaunchToken { function burn(uint256) external; function hook() external view returns (address); function poolId() external view returns (bytes32); function taxRatePips() external view returns (uint24); }

/// Token moves that tolerate tokens answering nothing, and a transient lock.
abstract contract Base {
    error TransferFailed(address token);
    error Locked();
    error Unauthorized();

    uint160 internal constant MIN_LIMIT = 4295128740;
    uint160 internal constant MAX_LIMIT = 1461446703485210103287273052203988822378723970341;

    modifier lock() {
        assembly { if tload(0) { mstore(0, 0x0f2e5b6c) revert(28, 4) } tstore(0, 1) }
        _;
        assembly { tstore(0, 0) }
    }

    function _send(address c, address to, uint256 v) internal {
        if (v == 0) return;
        if (c == address(0)) { (bool ok,) = to.call{value: v}(""); if (!ok) revert TransferFailed(c); }
        else _call(c, abi.encodeWithSelector(0xa9059cbb, to, v));
    }
    function _approve(address c, address to, uint256 v) internal { _call(c, abi.encodeWithSelector(0x095ea7b3, to, v)); }
    function _call(address c, bytes memory d) private {
        (bool ok, bytes memory r) = c.call(d);
        if (!ok || (r.length > 0 && !abi.decode(r, (bool))) || c.code.length == 0) revert TransferFailed(c);
    }
    function _bal(address c) internal view returns (uint256) { return c == address(0) ? address(this).balance : IERC20(c).balanceOf(address(this)); }
    function _pay(IPM pm, address c, uint256 v) internal {
        if (v == 0) return;
        if (c == address(0)) pm.settle{value: v}();
        else { pm.sync(c); _send(c, address(pm), v); pm.settle(); }
    }
}
