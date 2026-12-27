// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./Base.sol";
import {Rules, Rulebook} from "./Rules.sol";

interface IHookFees { function claim(bytes32 poolId, address to) external returns (uint256); function updateRecipient(bytes32 poolId, address to) external; function recipientOf(bytes32) external view returns (address); }
interface ISlots { function rotate(address to) external; function recipients() external view returns (address[] memory); }
interface IFactoryOf { function isComposite(address) external view returns (bool); }

/// @notice Lets any Montra coin feed a basket: its creator points some of the coin's fees here, and anyone can push what
///         has collected into every share. The creator keeps the right to change the share or take the fees back.
/// @dev One contract for every coin. What each coin has earned is measured as it arrives, one coin at a time.
contract Feeder is Base {
    Rulebook public immutable book;
    address public immutable platform;
    uint256 public immutable platformBps;
    struct Line { address owner; address rules; uint16 share; }
    mapping(bytes32 slot => Line) public lines; // by the slot that is paid, never by what a coin says of itself
    mapping(address who => uint256) public owed;
    mapping(address coin => uint256) public fed;
    event Pointed(address indexed coin, address indexed rules, address indexed owner, uint16 share);
    event Ran(address indexed coin, address indexed rules, uint256 toBasket, uint256 toOwner);
    event TakenBack(address indexed coin, address to);
    event Claimed(address indexed who, address to, uint256 amount);
    error OnlyHypePairs();
    error NotGhost();
    error NotYours();
    error NotHandedOver();
    constructor(Rulebook _b, address _p, uint256 _bps) { book = _b; platform = _p; platformBps = _bps; }
    receive() external payable {}

    /// Step one, by whoever is paid the coin's fees now. Step two is theirs too: name this contract as the new recipient
    /// (`updateRecipient` on the hook, or `rotate` on the coin's splitter).
    function point(address coin, address rules, uint16 share) external lock {
        if (!book.isGhost(rules) || Rules(rules).composite() == address(0)) revert NotGhost();
        if (share == 0 || share > 10000) revert NotYours();
        (address hook, bytes32 id, address split, bytes32 k) = _slot(coin, address(this)); // already handed over: only its owner may change it
        if (k != 0 && lines[k].owner == msg.sender) _settle(coin, lines[k], _bring(hook, id, split)); // what has collected follows the old terms
        else {
             (,, split, k) = _slot(coin, msg.sender);
            if (k == 0) revert NotYours();
            if ((split == address(0) ? IReward(coin).rewardAsset() : ISplitter(split).quote()) != address(0)) revert OnlyHypePairs();
        }
        Line storage l = lines[k]; l.owner = msg.sender;
        l.rules = rules; l.share = share;
        emit Pointed(coin, rules, msg.sender, share);
    }
    /// Anyone: bring in what the coin has earned and feed the basket.
    function run(address coin) external lock returns (uint256 toBasket, uint256 toOwner) {
        (address hook, bytes32 id, address split, bytes32 k) = _slot(coin, address(this));
        Line memory l = lines[k];
        if (k == 0 || l.owner == address(0)) revert NotHandedOver();
        return _settle(coin, l, _bring(hook, id, split));
    }
    function _settle(address coin, Line memory l, uint256 v) private returns (uint256 toBasket, uint256 toOwner) {
        if (v == 0) return (0, 0);
        toBasket = v * l.share / 10000; toOwner = v - toBasket;
        uint256 p = toBasket * platformBps / 10000; toBasket -= p;
        owed[platform] += p; owed[l.owner] += toOwner; fed[coin] += toBasket;
        if (toBasket > 0) Rules(l.rules).feed{value: toBasket}();
        emit Ran(coin, l.rules, toBasket, toOwner);
    }
    /// The owner takes the coin's fees back, to any address. What had collected until now is divided as before.
    function takeBack(address coin, address to) external lock {
        (address hook, bytes32 id, address split, bytes32 k) = _slot(coin, address(this));
        if (k == 0 || lines[k].owner != msg.sender || to == address(0)) revert NotYours();
        _settle(coin, lines[k], _bring(hook, id, split));
        delete lines[k];
        if (split != address(0)) ISlots(split).rotate(to);
        else IHookFees(hook).updateRecipient(id, to);
        emit TakenBack(coin, to);
    }
    function claim(address to) external lock returns (uint256 v) { v = owed[msg.sender]; owed[msg.sender] = 0; _send(address(0), to, v); emit Claimed(msg.sender, to, v); }

    function _bring(address hook, bytes32 id, address split) private returns (uint256) {
        uint256 b = address(this).balance;
        if (split == address(0)) IHookFees(hook).claim(id, address(this));
        else { try ISplitter(split).distribute() {} catch {} uint256 due = ISplitter(split).owed(address(this)); if (due > 0) ISplitter(split).collect(address(this), due); }
        return address(this).balance - b;
    }
    /// The slot through which `who` is paid this coin's fees now; `k` is zero if there is none. Everything is read once.
    function _slot(address coin, address who) private view returns (address hook, bytes32 id, address split, bytes32 k) {
        hook = ILaunchToken(coin).hook(); id = ILaunchToken(coin).poolId();
        address to = IHookFees(hook).recipientOf(id);
        if (to == who) return (hook, id, address(0), keccak256(abi.encode(hook, id)));
        if (to.code.length == 0) return (hook, id, address(0), 0);
        try ISlots(to).recipients() returns (address[] memory r) { for (uint256 i; i < r.length; ++i) if (r[i] == who) return (hook, id, to, keccak256(abi.encode(to, i))); } catch {}
    }
}
interface IReward { function rewardAsset() external view returns (address); }
