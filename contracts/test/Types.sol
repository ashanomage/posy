// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
// Made by test/make_types.py from the build. Do not edit.
import "../src/Base.sol";
interface PosyLauncher {
    struct Basket {
        string name;
        string symbol;
        Leg[] legs;
        uint256 shares;
        uint256 minShares;
        uint256 poolHype;
        Rule rule;
        uint8 skip;
    }

    struct Coin {
        ILaunchFactory.Params params;
        ILaunchFactory.Choice choice;
        PoolKey[] quotePath;
        uint256 firstBuyHype;
        uint16 toBasketBps;
        uint16[4] split;
    }

    struct Leg {
        address token;
        PoolKey[] path;
        uint256 hype;
        uint256 minOut;
        bool claim;
        PoolKey[][] routes;
    }

    struct Rule {
        bool on;
        uint256 fee;
        uint16 toHolders;
        uint256 cap;
        uint64 opensAt;
    }

    error BadLeg(uint256 i);
    error BadSplit();
    error Empty();
    error Locked();
    error NeedMoreHype(uint256 sent, uint256 need);
    error NoPath(address token);
    error NoPool(bytes32 id);
    error TooFewShares(uint256 made, uint256 min);
    error TooLittle(address token, uint256 got, uint256 min);
    error TransferFailed(address token);
    error Unauthorized();

    event Launched(
        address indexed creator,
        address indexed coin,
        address indexed basket,
        bytes32 poolId,
        uint256 shares,
        uint256 poolHype,
        address rules
    );

    receive() external payable;

    function HOLDERS() external view returns (address);
    function ZAP() external view returns (address);
    function book() external view returns (Rulebook);
    function composites() external view returns (address);
    function launch(Coin memory c, Basket memory b) external payable returns (address coin, address basket);
    function launchpad() external view returns (address);
    function locker() external view returns (BasketLocker);
    function platform() external view returns (address);
    function platformBps() external view returns (uint16);
    function pm() external view returns (address);
    function unlockCallback(bytes memory d) external returns (bytes memory);
    function works() external view returns (Works);
    function wrapped() external view returns (address);
}

interface BasketLocker {
    error AlreadyOpen();
    error Locked();
    error NotOpen();
    error NothingToLock();
    error PoolTaken();
    error TransferFailed(address token);
    error Unauthorized();

    event Claimed(address indexed who, address indexed currency, address to, uint256 amount);
    event Collected(address indexed basket, uint256 hype, uint256 shares);
    event CreatorMoved(address indexed basket, address indexed from, address indexed to);
    event Opened(
        address indexed basket,
        address indexed creator,
        uint128 near,
        uint128 wide,
        uint160 sqrtPriceX96,
        uint256 hype,
        uint256 shares
    );

    receive() external payable;

    function BPS() external view returns (uint256);
    function EDGE() external view returns (int24);
    function FEE() external view returns (uint24);
    function HALF_RANGE() external view returns (int24);
    function SPACING() external view returns (int24);
    function claim(address currency, address to) external returns (uint256 v);
    function claimMany(address[] memory baskets, address to) external;
    function collect(address basket) external returns (uint256 hype, uint256 shares);
    function keyOf(address basket) external pure returns (PoolKey memory);
    function launcher() external view returns (address);
    function locks(address basket)
        external
        view
        returns (address creator, int24 lower, int24 upper, uint128 near, uint128 wide);
    function moveCreator(address basket, address to) external;
    function open(address basket, address creator, uint256 shares, uint256 cost, address refund) external payable;
    function owed(address who, address currency) external view returns (uint256);
    function platform() external view returns (address);
    function platformBps() external view returns (uint256);
    function pm() external view returns (address);
    function unlockCallback(bytes memory d) external returns (bytes memory);
}

interface Works {
    error LessThanAsked(uint256 got, uint256 min);
    error Locked();
    error MovedTooFar();
    error NotOurs();
    error TooSoon(uint256 readyAt);
    error TransferFailed(address token);
    error Unauthorized();

    event Burned(address indexed coin, uint256 spent, uint256 burned);
    event CashedIn(address indexed coin, address indexed who, uint256 coins, uint256 shares);
    event Raised(address indexed coin, address indexed basket, uint256 spent, uint256 shares);
    event Watched(address indexed coin, address indexed basket, uint16 floorBps);

    receive() external payable;

    function REACH() external view returns (uint256);
    function REST() external view returns (uint256);
    function STEP() external view returns (uint256);
    function cashIn(address coin, uint256 coins, uint256 minShares, address to) external returns (uint256 shares);
    function eyes(bytes32 poolId) external view returns (uint192 seen, uint64 at);
    function jobs(address coin)
        external
        view
        returns (
            address splitter,
            address basket,
            uint16 floorBps,
            uint256 burnPot,
            uint256 floorPot,
            uint256 shares,
            uint256 burned,
            uint256 spentOnBurn,
            uint256 spentOnFloor
        );
    function launcher() external view returns (address);
    function pm() external view returns (address);
    function raise(address coin) external returns (uint256 used, uint256 out);
    function run(address coin) external returns (uint256 used, uint256 out);
    function unlockCallback(bytes memory d) external returns (bytes memory);
    function watch(address coin, address basket, uint16 floorBps) external;
    function worth(address coin, uint256 coins) external view returns (uint256);
}

interface Rules {
    error AlreadySet();
    error Locked();
    error NoSuchUnits();
    error NotOpenYet(uint256 opensAt);
    error OneWay();
    error SoldOut(uint256 left);
    error TransferFailed(address token);
    error Unauthorized();
    error Unpaid();
    error WrongPayment(uint256 sent, uint256 need);

    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Entered(uint256 shares, uint256 paid, uint256 toMaker, uint256 toShares);
    event Fed(address indexed by, uint256 amount);
    event Transfer(address indexed from, address indexed to, uint256 value);

    function DRIP() external view returns (uint256);
    function allowance(address, address spender) external view returns (uint256);
    function approve(address spender, uint256 v) external returns (bool);
    function balanceOf(address a) external view returns (uint256 v);
    function book() external view returns (Rulebook);
    function buy(address to, uint256 shares) external payable;
    function cap() external view returns (uint256);
    function claimRewards(address to) external returns (uint256 v);
    function composite() external view returns (address);
    function composites() external view returns (address);
    function cost(uint256 shares) external view returns (uint256 c);
    function decimals() external view returns (uint8);
    function earned(address who) external view returns (uint256 v);
    function fedTotal() external view returns (uint256);
    function fee() external view returns (uint256);
    function feed() external payable;
    function left() external view returns (uint256);
    function maker() external view returns (address);
    function name() external view returns (string memory);
    function opensAt() external view returns (uint64);
    function platform() external view returns (address);
    function platformBps() external view returns (uint256);
    function ready() external view returns (uint256);
    function rewardAsset() external view returns (address);
    function set(
        address _maker,
        uint256 _fee,
        uint16 _toHolders,
        uint256 _cap,
        uint64 _opensAt,
        address to,
        uint256 first
    ) external;
    function streamAt() external view returns (uint64);
    function streamEnd() external view returns (uint64);
    function streaming() external view returns (uint256);
    function swap(address to, bool zeroForOne, int256 amount, uint160, bytes memory data)
        external
        returns (int256 a0, int256 a1);
    function symbol() external view returns (string memory);
    function toHolders() external view returns (uint16);
    function token0() external view returns (address);
    function token1() external view returns (address);
    function totalSupply() external view returns (uint256);
    function transfer(address to, uint256 v) external returns (bool);
    function transferFrom(address from, address to, uint256 v) external returns (bool);
    function wrapped() external view returns (address);
}

interface Rulebook {
    error BadRules();

    event RulesMade(
        address indexed leg, address indexed maker, uint256 fee, uint16 toHolders, uint256 cap, uint64 opensAt
    );

    function isGhost(address leg) external view returns (bool);
    function make(address maker, uint256 fee, uint16 toHolders, uint256 cap, uint64 opensAt, uint256 first)
        external
        returns (address leg);
    function master() external view returns (Rules);
}

interface Feeder {
    error Locked();
    error NotGhost();
    error NotHandedOver();
    error NotYours();
    error OnlyHypePairs();
    error TransferFailed(address token);
    error Unauthorized();

    event Claimed(address indexed who, address to, uint256 amount);
    event Pointed(address indexed coin, address indexed rules, address indexed owner, uint16 share);
    event Ran(address indexed coin, address indexed rules, uint256 toBasket, uint256 toOwner);
    event TakenBack(address indexed coin, address to);

    receive() external payable;

    function book() external view returns (Rulebook);
    function claim(address to) external returns (uint256 v);
    function fed(address coin) external view returns (uint256);
    function lines(bytes32 slot) external view returns (address owner, address rules, uint16 share);
    function owed(address who) external view returns (uint256);
    function platform() external view returns (address);
    function platformBps() external view returns (uint256);
    function point(address coin, address rules, uint16 share) external;
    function run(address coin) external returns (uint256 toBasket, uint256 toOwner);
    function takeBack(address coin, address to) external;
}

interface One {
    struct Launch {
        string name;
        string symbol;
        string uri;
        uint256 supply;
        bytes32 salt;
        uint24 fee;
        uint256 opening;
        uint256 minCoins;
        address pair;
        uint256 shares;
        PoolKey[][] routes;
    }

    error BadLaunch();
    error CoinPoolTaken();
    error Expired();
    error Locked();
    error NoMarket();
    error Partial();
    error TooLittle(uint256 got, uint256 min);
    error TransferFailed(address token);
    error Unauthorized();

    event Bought(address indexed coin, address indexed who, uint256 hype, uint256 shares, uint256 coins);
    event Claimed(address indexed who, address indexed currency, address to, uint256 amount);
    event Collected(address indexed coin, uint256 shares, uint256 burned);
    event Launched(
        address indexed coin,
        address indexed pair,
        address indexed creator,
        bytes32 poolId,
        uint24 fee,
        uint256 supply,
        uint256 opening,
        uint256 firstShares,
        uint256 firstCoins
    );
    event OwnerMoved(address indexed coin, address indexed from, address indexed to);
    event PlatformMoved(address indexed from, address indexed to);
    event Sold(address indexed coin, address indexed who, uint256 coins, uint256 shares, uint256 hype);

    receive() external payable;

    function PLATFORM_PIPS() external view returns (uint256);
    function REACH() external view returns (int24);
    function SPACING() external view returns (int24);
    function ZAP() external view returns (address);
    function acceptPlatform() external;
    function buy(
        address coin,
        uint256 shares,
        PoolKey[][] memory routes,
        uint256 minCoins,
        address to,
        uint256 deadline
    ) external payable returns (uint256 out);
    function claim(address currency, address to) external returns (uint256 v);
    function claimHype(
        address coin,
        PoolKey[][] memory routes,
        uint256 skip,
        uint256 minHype,
        address to,
        uint256 deadline
    ) external returns (uint256 out);
    function claimMany(address[] memory coins, address to) external;
    function collect(address coin) external returns (uint256 shares, uint256 burned);
    function composites() external view returns (address);
    function door() external view returns (Door);
    function keyOf(address coin) external view returns (PoolKey memory);
    function launch(Launch memory l, PosyLauncher.Basket memory basket)
        external
        payable
        returns (address coin, address pair, uint256 out);
    function maker() external view returns (address);
    function markets(address coin)
        external
        view
        returns (address pair, address owner, uint24 fee, int24 lower, uint128 liquidity);
    function master() external view returns (Rules);
    function moveOwner(address coin, address to) external;
    function movePlatform(address to) external;
    function nextPlatform() external view returns (address);
    function owed(address who, address currency) external view returns (uint256);
    function platform() external view returns (address);
    function pm() external view returns (address);
    function sell(
        address coin,
        uint256 coins,
        PoolKey[][] memory routes,
        uint256 skip,
        uint256 minHype,
        address to,
        uint256 deadline
    ) external returns (uint256 out);
    function sellForShares(address coin, uint256 coins, uint256 minShares, address to, uint256 deadline)
        external
        returns (uint256 out);
    function trade(address coin, uint256 coins, uint256 min, address to, uint256 deadline)
        external
        payable
        returns (uint256 out);
    function unlockCallback(bytes memory d) external returns (bytes memory);
}

interface Coin {
    error BadPermit();
    error Started();

    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Transfer(address indexed from, address indexed to, uint256 value);

    function DOMAIN_SEPARATOR() external view returns (bytes32);
    function allowance(address from, address to) external view returns (uint256);
    function approve(address to, uint256 v) external returns (bool);
    function balanceOf(address) external view returns (uint256);
    function burn(uint256 v) external;
    function creator() external view returns (address);
    function decimals() external view returns (uint8);
    function market() external view returns (address);
    function metadataURI() external view returns (string memory);
    function name() external view returns (string memory);
    function nonces(address) external view returns (uint256);
    function permit(address o, address to, uint256 v, uint256 deadline, uint8 yv, bytes32 r, bytes32 s) external;
    function start(string memory n, string memory s, string memory uri, uint256 supply, address by) external;
    function symbol() external view returns (string memory);
    function totalSupply() external view returns (uint256);
    function transfer(address to, uint256 v) external returns (bool);
    function transferFrom(address from, address to, uint256 v) external returns (bool);
}

interface Door {
    struct ModifyParams {
        int24 tickLower;
        int24 tickUpper;
        int256 liquidityDelta;
        bytes32 salt;
    }

    struct SwapParams {
        bool zeroForOne;
        int256 amountSpecified;
        uint160 sqrtPriceLimitX96;
    }

    error BadRoute();
    error Locked();
    error NotEmpty();
    error NotHere();
    error TooDear();
    error TransferFailed(address token);
    error Unauthorized();
    error Unfilled();

    event Opened(address indexed coin, address indexed pair, bytes32 poolId);
    event Traded(address indexed coin, bool buying, uint256 hype, uint256 shares, uint256 coins);

    receive() external payable;

    function FLAGS() external view returns (uint160);
    function afterSwap(address, PoolKey memory k, SwapParams memory p, int256, bytes memory)
        external
        returns (bytes4, int128);
    function beforeAddLiquidity(address, PoolKey memory, ModifyParams memory, bytes memory)
        external
        pure
        returns (bytes4);
    function beforeInitialize(address, PoolKey memory, uint160) external pure returns (bytes4);
    function beforeSwap(address, PoolKey memory k, SwapParams memory p, bytes memory)
        external
        returns (bytes4, int256, uint24);
    function gather(PoolKey[][] memory r, uint256[] memory need, uint256 most) external returns (uint256 cost);
    function keyOf(address coin) external view returns (PoolKey memory);
    function level(address coin, uint256 shares) external payable returns (uint160 at);
    function mark(address coin) external;
    function one() external view returns (address);
    function open(address coin, address pair, uint24 fee, PoolKey[][] memory routes) external payable returns (bool);
    function pm() external view returns (address);
    function poke(address coin) external;
    function show(address coin, bool buying, bool named, uint256 hype, uint256 coins) external;
    function unlockCallback(bytes memory b) external returns (bytes memory);
    function wayOf(address coin)
        external
        view
        returns (address pair, uint24 fee, uint256 kept, PoolKey[][] memory routes);
    function wrapped() external view returns (address);
}

interface Purse {
    function pull(address one, address coin, address pair) external;
}

interface Steward {
    struct Next {
        uint16 burn;
        uint16 hold;
        uint40 at;
        Payee[] payees;
    }

    struct Payee {
        address to;
        uint16 bps;
    }

    struct Plan {
        uint16 burn;
        uint16 hold;
        Payee[] payees;
    }

    error BadPlan();
    error Closed();
    error Expired();
    error LessForCommunity();
    error Locked();
    error NotHere();
    error NotLead();
    error NotReady();
    error Nothing();
    error TooLittle(uint256 got, uint256 min);
    error TooSoon(uint256 readyAt);
    error TransferFailed(address token);
    error Unauthorized();

    event Asked(uint256 indexed id, address indexed coin, address indexed by, address lead, string words);
    event Backed(uint256 indexed id, address indexed who, uint256 backing);
    event Burned(address indexed coin, uint256 spent, uint256 burned);
    event Claimed(address indexed who, address indexed pair, address to, uint256 shares, uint256 hype);
    event Here(address indexed coin, address indexed lead);
    event Joined(address indexed coin, address indexed lead, address purse, uint16 burn, uint16 hold);
    event JudgeMoved(address indexed from, address indexed to);
    event Judged(uint256 indexed id, bool yes, string words);
    event LeadMoved(address indexed coin, address indexed from, address indexed to, uint256 request);
    event PlanAnnounced(address indexed coin, uint16 burn, uint16 hold, Payee[] payees, uint256 at);
    event PlanDropped(address indexed coin);
    event PlanSet(address indexed coin, uint16 burn, uint16 hold, Payee[] payees);
    event Settled(address indexed coin, uint256 creator, uint256 burn, uint256 hold);
    event Staked(address indexed coin, address indexed who, uint256 coins);
    event Unstaked(address indexed coin, address indexed who, uint256 coins);

    function BACKING() external view returns (uint256);
    function BPS() external view returns (uint256);
    function DRIP() external view returns (uint256);
    function NOTICE() external view returns (uint256);
    function REST() external view returns (uint256);
    function SILENCE() external view returns (uint256);
    function STALE() external view returns (uint256);
    function ZAP() external view returns (address);
    function accept(address coin) external;
    function acceptJudge() external;
    function ask(address coin, address lead, string memory words) external returns (uint256 id);
    function back(address coin, uint256 id) external;
    function buyback(address coin) external returns (uint256 used, uint256 out);
    function change(address coin, Plan memory p) external;
    function circulating(address coin) external view returns (uint256);
    function claim(address[] memory list, address to) external;
    function claimHype(
        address coin,
        PoolKey[][] memory routes,
        uint256 skip,
        uint256 minHype,
        address to,
        uint256 deadline
    ) external returns (uint256 out);
    function coins(address coin)
        external
        view
        returns (
            address lead,
            uint16 burn,
            uint16 hold,
            uint40 seen,
            address pair,
            uint32 epoch,
            address nextLead,
            uint256 burnPot,
            uint256 burned,
            uint256 spent,
            uint192 eye,
            uint40 eyeAt
        );
    function count() external view returns (uint256);
    function drop(address coin) external;
    function enact(address coin) external;
    function handOver(address coin, address to) external;
    function here(address coin) external;
    function join(address coin, address lead, Plan memory p) external returns (address at);
    function judge() external view returns (address);
    function judged(uint256 id, bool yes, string memory words) external;
    function live(address coin) external view returns (bool);
    function moveJudge(address to) external;
    function needed(address coin) external view returns (uint256);
    function nextJudge() external view returns (address);
    function nextOf(address coin) external view returns (Next memory);
    function one() external view returns (address);
    function owed(address who, address pair) external view returns (uint256);
    function payeesOf(address coin) external view returns (Payee[] memory);
    function pm() external view returns (address);
    function purse() external view returns (address);
    function purseOf(address coin) external view returns (address);
    function readyAt(uint256 id) external view returns (uint256 bySilence, uint256 byBacking);
    function requests(uint256)
        external
        view
        returns (
            address coin,
            address by,
            address lead,
            uint32 epoch,
            uint40 at,
            uint40 okAt,
            uint40 fullAt,
            bool closed,
            uint256 backing,
            uint256 need
        );
    function settle(address coin) external;
    function stake(address coin, uint256 v) external;
    function stakeOf(address coin, address who) external view returns (uint256 coins, uint256 acc, uint256 backs);
    function stakeWithPermit(address coin, uint256 v, uint256 deadline, uint8 yv, bytes32 r, bytes32 s) external;
    function stakes(address coin)
        external
        view
        returns (uint256 total, uint256 waiting, uint256 acc, uint40 at, uint256 paid);
    function takeOver(uint256 id) external;
    function unlockCallback(bytes memory d) external returns (bytes memory);
    function unstake(address coin, uint256 v) external;
    function withdraw(uint256 id) external;
}

interface Start {
    error Locked();
    error NotYours();
    error TransferFailed(address token);
    error Unauthorized();

    event Started(address indexed coin, address indexed creator);

    receive() external payable;

    function launch(One.Launch memory l, PosyLauncher.Basket memory basket, Steward.Plan memory plan)
        external
        payable
        returns (address coin, address pair, uint256 out);
    function one() external view returns (address);
    function steward() external view returns (Steward);
}

