// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./Base.sol";
import {FullMath} from "./lib/FullMath.sol";

interface IOne {
    function markets(address) external view returns (address pair, address owner, uint24 fee, int24 lower, uint128 liquidity);
    function keyOf(address) external view returns (PoolKey memory);
    function collect(address) external returns (uint256, uint256);
    function claim(address currency, address to) external returns (uint256);
    function moveOwner(address coin, address to) external;
}
interface ICoin { function burn(uint256) external; function permit(address, address, uint256, uint256, uint8, bytes32, bytes32) external; }
interface IZapSell { struct Sell { address composite; uint256 shares; uint256 skipMask; uint256[] minAssets; PoolKey[][] routes; uint256[] minOut; address to; uint256 deadline; } function zapOut(Sell calldata s) external returns (uint256[] memory, uint256[] memory); }

/// @notice Owns one coin's fees, for good. It can only bring them to the steward: there is no way to hand them on.
contract Purse {
    address private immutable steward;
    constructor() { steward = msg.sender; }
    function pull(IOne one, address coin, address pair) external { require(msg.sender == steward); one.collect(coin); one.claim(pair, steward); }
}

/// @notice Keeps the promises a creator makes about a coin's fees, and lets a community take over a coin that was left behind.
///         - What is promised to the community (buying back and burning, or paying those who stake the coin) can only grow.
///         - Any other change, who is paid or burn against stakers, is announced on the chain and waits three days.
///         - A coin's lead can be replaced only when the judge (Posy) agrees AND either the lead has been silent for a week and stays
///           silent for three more days, or stakers with a fifth of all coins in circulation have stood behind it for three days.
///           Neither the judge nor the stakers can do it alone, and a takeover never touches the community's part or money already earned.
/// @dev No owner. The judge can say yes or no to a request and hand that job on, nothing else: no pause, no upgrade, no way to any money.
///      Fees come as shares of the composite the coin trades against, and are kept apart for each coin by a purse of its own.
contract Steward is Base {
    uint256 public constant BPS = 10000;
    uint256 public constant NOTICE = 3 days;
    uint256 public constant SILENCE = 7 days;
    uint256 public constant STALE = 30 days;   // a yes from the judge is good this long
    uint256 public constant BACKING = 2000;    // of the coins in circulation
    uint256 public constant DRIP = 3 days;     // the stakers' part is paid out over this long
    uint256 public constant REST = 10 minutes; // between two buybacks
    uint256 private constant ONE_ = 1e36;
    IZapSell public constant ZAP = IZapSell(0x8D92c4691A737840C7555Fc00FbbB84df5190490);
    IPM public immutable pm;
    IOne public immutable one;
    address public immutable purse; // the program every purse runs
    address public judge;
    address public nextJudge;

    struct Coin { address lead; uint16 burn; uint16 hold; uint40 seen; address pair; uint32 epoch; address nextLead; uint256 burnPot; uint256 burned; uint256 spent; uint192 eye; uint40 eyeAt; }
    struct Stakes { uint256 total; uint256 waiting; uint256 acc; uint40 at; uint256 paid; }
    struct Stake { uint256 coins; uint256 acc; uint256 backs; }
    struct Payee { address to; uint16 bps; } // of the creator's part
    struct Plan { uint16 burn; uint16 hold; Payee[] payees; }
    struct Next { uint16 burn; uint16 hold; uint40 at; Payee[] payees; }
    struct Request { address coin; address by; address lead; uint32 epoch; uint40 at; uint40 okAt; uint40 fullAt; bool closed; uint256 backing; uint256 need; }
    mapping(address coin => Coin) public coins;
    mapping(address coin => Stakes) public stakes;
    mapping(address coin => mapping(address who => Stake)) public stakeOf;
    mapping(address coin => Payee[]) private payees;
    mapping(address coin => Next) private nexts;
    mapping(address who => mapping(address pair => uint256)) public owed;
    Request[] public requests;

    event Joined(address indexed coin, address indexed lead, address purse, uint16 burn, uint16 hold);
    event PlanSet(address indexed coin, uint16 burn, uint16 hold, Payee[] payees);
    event PlanAnnounced(address indexed coin, uint16 burn, uint16 hold, Payee[] payees, uint256 at);
    event PlanDropped(address indexed coin);
    event LeadMoved(address indexed coin, address indexed from, address indexed to, uint256 request);
    event Here(address indexed coin, address indexed lead);
    event Settled(address indexed coin, uint256 creator, uint256 burn, uint256 hold);
    event Burned(address indexed coin, uint256 spent, uint256 burned);
    event Staked(address indexed coin, address indexed who, uint256 coins);
    event Unstaked(address indexed coin, address indexed who, uint256 coins);
    event Claimed(address indexed who, address indexed pair, address to, uint256 shares, uint256 hype);
    event Asked(uint256 indexed id, address indexed coin, address indexed by, address lead, string words);
    event Judged(uint256 indexed id, bool yes, string words);
    event Backed(uint256 indexed id, address indexed who, uint256 backing);
    event JudgeMoved(address indexed from, address indexed to);
    error BadPlan(); error LessForCommunity(); error NotLead(); error NotHere(); error TooSoon(uint256 readyAt); error NotReady(); error Closed(); error Nothing(); error TooLittle(uint256 got, uint256 min); error Expired();

    constructor(IPM _pm, IOne _one, address _judge) { if (_judge == address(0)) revert Unauthorized(); pm = _pm; one = _one; judge = _judge; purse = address(new Purse()); requests.push(); } // no request is number nought
    modifier onlyLead(address coin) { if (msg.sender != coins[coin].lead) revert NotLead(); _; coins[coin].seen = uint40(block.timestamp); }

    // --- coming in
    function purseOf(address coin) public view returns (address) {
        return address(uint160(uint256(keccak256(abi.encodePacked(hex"ff", address(this), bytes32(uint256(uint160(coin))), keccak256(abi.encodePacked(hex"3d602d80600a3d3981f3363d3d373d3d3d363d73", purse, hex"5af43d82803e903d91602b57fd5bf3")))))));
    }
    /// Whether this contract really holds the coin's fees now.
    function live(address coin) public view returns (bool) { (, address o,,,) = one.markets(coin); return o == purseOf(coin); }
    /// First step, by whoever owns the coin's fees now. The second is `one.moveOwner(coin, purseOf(coin))`, and that one is for good.
    function join(address coin, address lead, Plan calldata p) external lock returns (address at) {
        (address pair, address o,,,) = one.markets(coin); if (o != msg.sender || pair == address(0)) revert Unauthorized(); if (lead == address(0)) revert BadPlan();
        one.collect(coin); // what was earned before this belongs to who owned it then
        Coin storage c = coins[coin]; at = purseOf(coin);
        if (at.code.length == 0) { address m = purse; bytes32 s = bytes32(uint256(uint160(coin))); address made;
            assembly { let f := mload(64) mstore(f, 0x3d602d80600a3d3981f3363d3d373d3d3d363d73000000000000000000000000) mstore(add(f, 20), shl(96, m)) mstore(add(f, 40), 0x5af43d82803e903d91602b57fd5bf30000000000000000000000000000000000) made := create2(0, f, 55, s) }
            if (made != at) revert NotHere(); }
        c.pair = pair; c.lead = lead; c.nextLead = address(0); c.seen = uint40(block.timestamp); ++c.epoch; c.eye = uint192(_dear(coin)); c.eyeAt = uint40(block.timestamp); delete nexts[coin];
        emit Joined(coin, lead, at, p.burn, p.hold); _set(coin, p.burn, p.hold, p.payees);
    }

    // --- the plan
    function payeesOf(address coin) external view returns (Payee[] memory) { return payees[coin]; }
    function nextOf(address coin) external view returns (Next memory) { return nexts[coin]; }
    function _set(address coin, uint16 burn, uint16 hold, Payee[] memory p) private {
        _fine(burn, hold, p); Coin storage c = coins[coin]; c.burn = burn; c.hold = hold; delete payees[coin]; for (uint256 i; i < p.length; ++i) payees[coin].push(p[i]); emit PlanSet(coin, burn, hold, p);
    }
    function _fine(uint16 burn, uint16 hold, Payee[] memory p) private pure {
        uint256 sum; for (uint256 i; i < p.length; ++i) { if (p[i].to == address(0) || p[i].bps == 0) revert BadPlan(); sum += p[i].bps; }
        if (uint256(burn) + hold > BPS || p.length == 0 || p.length > 5 || sum != BPS) revert BadPlan();
    }
    /// More for the community, with nobody else's part touched, counts at once. Everything else is announced and waits.
    function change(address coin, Plan calldata p) external lock onlyLead(coin) {
        _fine(p.burn, p.hold, p.payees); Coin storage c = coins[coin]; if (uint256(p.burn) + p.hold < uint256(c.burn) + c.hold) revert LessForCommunity();
        if (p.burn >= c.burn && p.hold >= c.hold && keccak256(abi.encode(p.payees)) == keccak256(abi.encode(payees[coin]))) { _settle(coin); delete nexts[coin]; _set(coin, p.burn, p.hold, p.payees); return; }
        Next storage n = nexts[coin]; delete n.payees; n.burn = p.burn; n.hold = p.hold; n.at = uint40(block.timestamp + NOTICE); for (uint256 i; i < p.payees.length; ++i) n.payees.push(p.payees[i]);
        emit PlanAnnounced(coin, p.burn, p.hold, p.payees, n.at);
    }
    /// Anyone may put an announced plan in force when its time has come. What was earned until now is paid by the old one.
    function enact(address coin) external lock {
        Next memory n = nexts[coin]; if (n.at == 0) revert Nothing(); if (block.timestamp < n.at) revert TooSoon(n.at);
        if (uint256(n.burn) + n.hold < uint256(coins[coin].burn) + coins[coin].hold) revert LessForCommunity(); _settle(coin); delete nexts[coin]; _set(coin, n.burn, n.hold, n.payees);
    }
    function drop(address coin) external lock onlyLead(coin) { delete nexts[coin]; emit PlanDropped(coin); }
    /// A sign of life.
    function here(address coin) external onlyLead(coin) { emit Here(coin, msg.sender); }
    /// The lead's job can be handed on, in two steps. Who is paid does not change with it.
    function handOver(address coin, address to) external onlyLead(coin) { coins[coin].nextLead = to; }
    function accept(address coin) external lock { Coin storage c = coins[coin]; if (msg.sender != c.nextLead) revert NotLead(); _lead(coin, msg.sender, 0); }
    function _lead(address coin, address to, uint256 id) private { Coin storage c = coins[coin]; emit LeadMoved(coin, c.lead, to, id); c.lead = to; c.nextLead = address(0); c.seen = uint40(block.timestamp); }

    // --- the fees
    function settle(address coin) external lock { _settle(coin); }
    function _settle(address coin) private {
        Coin storage c = coins[coin]; if (!live(coin)) return;
        uint256 b0 = _bal(c.pair); Purse(purseOf(coin)).pull(one, coin, c.pair); uint256 v = _bal(c.pair) - b0; if (v == 0) return;
        uint256 b = v * c.burn / BPS; uint256 h = v * c.hold / BPS; uint256 rest = v - b - h; c.burnPot += b;
        if (h > 0) { _drip(coin); stakes[coin].waiting += h; }
        Payee[] storage p = payees[coin]; uint256 left = rest; for (uint256 i; i < p.length; ++i) { uint256 x = i + 1 == p.length ? left : rest * p[i].bps / BPS; left -= x; owed[p[i].to][c.pair] += x; }
        emit Settled(coin, rest, b, h);
    }
    /// Pays out what somebody is owed from these coins, as creator or as staker, in shares of what each coin trades against.
    function claim(address[] calldata list, address to) external lock {
        if (to == address(0)) revert Unauthorized();
        for (uint256 i; i < list.length; ++i) { uint256 v = _due(list[i]); if (v == 0) continue; address pair = coins[list[i]].pair; _send(pair, to, v); emit Claimed(msg.sender, pair, to, v, 0); }
    }
    /// The same for one coin, in HYPE: the shares are taken apart and what is inside is sold. `skip` marks tokens to give up, for the day one of them cannot move any more.
    function claimHype(address coin, PoolKey[][] calldata routes, uint256 skip, uint256 minHype, address to, uint256 deadline) external lock returns (uint256 out) {
        if (block.timestamp > deadline) revert Expired(); if (to == address(0) || to == address(this)) revert Unauthorized(); uint256 v = _due(coin); if (v == 0) return 0;
        address pair = coins[coin].pair; uint256[] memory none = new uint256[](routes.length); uint256 b0 = to.balance; _approve(pair, address(ZAP), v);
        ZAP.zapOut(IZapSell.Sell(pair, v, skip, none, routes, none, to, block.timestamp)); out = to.balance - b0; if (out < minHype) revert TooLittle(out, minHype);
        emit Claimed(msg.sender, pair, to, v, out);
    }
    function _due(address coin) private returns (uint256 v) {
        _settle(coin); _touch(coin, msg.sender); Coin storage c = coins[coin]; if (msg.sender == c.lead) c.seen = uint40(block.timestamp); v = owed[msg.sender][c.pair]; owed[msg.sender][c.pair] = 0;
    }

    // --- staking
    function _drip(address coin) private {
        Stakes storage s = stakes[coin]; uint256 dt = block.timestamp - s.at; if (dt == 0) return;
        if (s.total == 0 || s.waiting == 0) { s.at = uint40(block.timestamp); return; }
        uint256 r = dt >= DRIP ? s.waiting : s.waiting * dt / DRIP; if (r == 0) return; s.at = uint40(block.timestamp); s.waiting -= r; s.paid += r; s.acc += r * ONE_ / s.total;
    }
    function _touch(address coin, address who) private {
        _drip(coin); Stake storage k = stakeOf[coin][who]; uint256 a = stakes[coin].acc; if (k.coins > 0) owed[who][coins[coin].pair] += FullMath.mulDiv(k.coins, a - k.acc, ONE_); k.acc = a;
    }
    /// Staked coins stay their owner's and can be taken out at any moment. They earn the stakers' part and can stand behind a takeover.
    function stake(address coin, uint256 v) public lock {
        if (coins[coin].pair == address(0) || v == 0) revert NotHere(); _touch(coin, msg.sender); Stake storage k = stakeOf[coin][msg.sender];
        (bool ok, bytes memory r) = coin.call(abi.encodeWithSelector(0x23b872dd, msg.sender, address(this), v)); if (!ok || !abi.decode(r, (bool))) revert TransferFailed(coin);
        k.coins += v; stakes[coin].total += v; if (k.backs != 0) { requests[k.backs].backing += v; _count(k.backs, msg.sender); } emit Staked(coin, msg.sender, v);
    }
    function stakeWithPermit(address coin, uint256 v, uint256 deadline, uint8 yv, bytes32 r, bytes32 s) external { try ICoin(coin).permit(msg.sender, address(this), v, deadline, yv, r, s) {} catch {} stake(coin, v); }
    function unstake(address coin, uint256 v) external lock {
        Stake storage k = stakeOf[coin][msg.sender]; if (v == 0 || v > k.coins) revert Nothing(); _touch(coin, msg.sender);
        k.coins -= v; stakes[coin].total -= v; if (k.backs != 0) { requests[k.backs].backing -= v; _count(k.backs, msg.sender); if (k.coins == 0) k.backs = 0; } _send(coin, msg.sender, v); emit Unstaked(coin, msg.sender, v);
    }

    // --- buying back
    /// Anyone may run it, once in ten minutes. One run moves the price by half the coin's own fee at most, so a buy in front of it and
    /// a sale behind it lose more to that fee than they can win. A price that has just jumped is waited out, as in Works.
    function buyback(address coin) external lock returns (uint256 used, uint256 out) {
        Coin storage c = coins[coin]; if (c.pair == address(0)) revert NotHere(); if (block.timestamp < c.eyeAt + REST) revert TooSoon(c.eyeAt + REST);
        _settle(coin); uint256 now_ = _dear(coin); uint256 n = (block.timestamp - c.eyeAt) / 60; if (n > 60) n = 60; uint256 most = c.eye; uint256 least = most;
        for (uint256 i; i < n; ++i) { most = most * 10000 / 9975; least = least * 9975 / 10000; }
        c.eye = uint192(now_ > most ? most : now_ < least ? least : now_); c.eyeAt = uint40(block.timestamp); if (c.burnPot == 0 || now_ > most) return (0, 0);
        (used, out) = abi.decode(pm.unlock(abi.encode(coin, c.pair, c.burnPot)), (uint256, uint256)); if (used == 0) return (0, 0);
        c.burnPot -= used; c.spent += used; c.burned += out; now_ = _dear(coin); if (now_ > c.eye) c.eye = uint192(now_); ICoin(coin).burn(out); emit Burned(coin, used, out);
    }
    function unlockCallback(bytes calldata d) external returns (bytes memory) {
        if (msg.sender != address(pm)) revert Unauthorized(); (address coin, address pair, uint256 v) = abi.decode(d, (address, address, uint256));
        PoolKey memory k = one.keyOf(coin); bool z = pair < coin; uint256 p = _price(k); uint256 step = uint256(k.fee) / 4; // a quarter of the fee on the root is half of it on the price
        int256 delta = pm.swap(k, SwapParams(z, -int256(v), uint160(z ? p - p * step / 1e6 : p + p * step / 1e6)), ""); int256 q = z ? delta >> 128 : int256(int128(delta)); int256 t = z ? int256(int128(delta)) : delta >> 128;
        if (q > 0 || t < 0) revert Nothing(); if (q < 0) _pay(pm, pair, uint256(-q)); if (t > 0) pm.take(coin, address(this), uint256(t)); return abi.encode(uint256(-q), uint256(t));
    }
    function _price(PoolKey memory k) private view returns (uint256) { return uint160(uint256(pm.extsload(keccak256(abi.encode(keccak256(abi.encode(k)), uint256(6)))))); }
    /// How dear the coin is, as a square root in Q96.
    function _dear(address coin) private view returns (uint256) { PoolKey memory k = one.keyOf(coin); uint256 p = _price(k); return k.currency1 == coin ? (1 << 192) / p : p; }

    // --- taking over
    /// Anyone may ask to lead a coin. It costs only gas and gives nothing by itself.
    function ask(address coin, address lead, string calldata words) external returns (uint256 id) {
        if (!live(coin) || lead == address(0)) revert NotHere(); if (bytes(words).length > 1000) revert BadPlan();
        id = requests.length; requests.push(Request(coin, msg.sender, lead, coins[coin].epoch, uint40(block.timestamp), 0, 0, false, 0, 0)); emit Asked(id, coin, msg.sender, lead, words);
    }
    function count() external view returns (uint256) { return requests.length - 1; }
    function withdraw(uint256 id) external { Request storage r = _open(id); if (msg.sender != r.by) revert Unauthorized(); r.closed = true; emit Judged(id, false, ""); }
    function judged(uint256 id, bool yes, string calldata words) external { if (msg.sender != judge) revert Unauthorized(); Request storage r = _open(id); if (yes) r.okAt = uint40(block.timestamp); else r.closed = true; emit Judged(id, yes, words); }
    function _open(uint256 id) private view returns (Request storage r) { if (id == 0) revert Closed(); r = requests[id]; if (r.closed || r.epoch != coins[r.coin].epoch) revert Closed(); }
    /// Puts all of one's staked coins behind a request, or takes them away from it with `id` nought.
    function back(address coin, uint256 id) external lock {
        Stake storage k = stakeOf[coin][msg.sender]; if (k.coins == 0) revert Nothing(); if (k.backs != 0) { requests[k.backs].backing -= k.coins; _count(k.backs, msg.sender); }
        if (id != 0) { Request storage r = _open(id); if (r.coin != coin) revert NotHere(); r.backing += k.coins; } k.backs = id; if (id != 0) _count(id, msg.sender);
    }
    /// Coins that somebody holds: all but those in the pools.
    function circulating(address coin) public view returns (uint256) { return IERC20(coin).totalSupply() - IERC20(coin).balanceOf(address(pm)); }
    function needed(address coin) public view returns (uint256) { uint256 n = circulating(coin) * BACKING / BPS; return n == 0 ? 1 : n; }
    /// The three days run from the moment there is enough, and start again when backers leave. What was enough then is written down: buying
    /// coins for a moment, which makes more of them circulate, cannot stop the clock. It must be enough once more on the day itself.
    function _count(uint256 id, address who) private {
        Request storage r = requests[id]; if (r.fullAt != 0 && r.backing < r.need) r.fullAt = 0; uint256 n = needed(r.coin);
        if (r.fullAt == 0 && r.backing >= n) { r.fullAt = uint40(block.timestamp); r.need = n; } emit Backed(id, who, r.backing);
    }
    /// When a request can be carried out, by silence and by backing; nought where it cannot as things stand.
    function readyAt(uint256 id) public view returns (uint256 bySilence, uint256 byBacking) {
        Request storage r = requests[id]; if (id == 0 || r.closed || r.okAt == 0 || r.epoch != coins[r.coin].epoch) return (0, 0);
        if (coins[r.coin].seen + SILENCE <= r.okAt) bySilence = r.okAt + NOTICE; if (r.fullAt != 0 && r.backing >= needed(r.coin)) byBacking = (r.fullAt > r.okAt ? r.fullAt : r.okAt) + NOTICE;
    }
    /// Anyone may carry it out. The old lead keeps what was earned until now; the community's part stays what it was.
    function takeOver(uint256 id) external lock {
        Request storage r = _open(id); (uint256 a, uint256 b) = readyAt(id); if (!(a != 0 && block.timestamp >= a || b != 0 && block.timestamp >= b) || block.timestamp > r.okAt + STALE) revert NotReady();
        address coin = r.coin; _settle(coin); r.closed = true; ++coins[coin].epoch; delete nexts[coin]; _lead(coin, r.lead, id); Payee[] memory p = new Payee[](1); p[0] = Payee(r.lead, uint16(BPS)); _set(coin, coins[coin].burn, coins[coin].hold, p);
    }
    /// In two steps, so that a mistyped address cannot end it.
    function moveJudge(address to) external { if (msg.sender != judge) revert Unauthorized(); nextJudge = to; }
    function acceptJudge() external { if (msg.sender != nextJudge) revert Unauthorized(); emit JudgeMoved(judge, msg.sender); judge = msg.sender; nextJudge = address(0); }
}
