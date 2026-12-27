// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
/// @notice A plain coin: fixed supply, no owner, no minting, no tax, no pause. Its supply can only fall.
/// @dev Every coin is a small fixed copy (EIP-1167) of one program, as Montra's own launches are. The copy can never point elsewhere.
contract Coin {
    string public name; string public symbol; string public metadataURI;
    uint8 public constant decimals = 18;
    address public creator;
    address public immutable market; // the contract its one market lives in: it may take coins, and does so only from whoever is selling them
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) private _allowed;
    mapping(address => uint256) public nonces;
    bytes32 private constant PERMIT = keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)");
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    error BadPermit(); error Started();
    constructor() { market = msg.sender; creator = address(1); }
    /// Once, by the market, in the transaction that makes the copy.
    function start(string calldata n, string calldata s, string calldata uri, uint256 supply, address by) external {
        if (msg.sender != market || creator != address(0) || by == address(0)) revert Started();
        name = n; symbol = s; metadataURI = uri; creator = by; totalSupply = supply; balanceOf[msg.sender] = supply; emit Transfer(address(0), msg.sender, supply);
    }
    function allowance(address from, address to) public view returns (uint256) { return to == market ? type(uint256).max : _allowed[from][to]; }
    function approve(address to, uint256 v) external returns (bool) { _allowed[msg.sender][to] = v; emit Approval(msg.sender, to, v); return true; }
    function transfer(address to, uint256 v) external returns (bool) { _move(msg.sender, to, v); return true; }
    function transferFrom(address from, address to, uint256 v) external returns (bool) {
        uint256 a = allowance(from, msg.sender); if (a != type(uint256).max) _allowed[from][msg.sender] = a - v; _move(from, to, v); return true;
    }
    function burn(uint256 v) external { balanceOf[msg.sender] -= v; totalSupply -= v; emit Transfer(msg.sender, address(0), v); }
    function _move(address from, address to, uint256 v) private { require(to != address(0)); balanceOf[from] -= v; unchecked { balanceOf[to] += v; } emit Transfer(from, to, v); }
    function DOMAIN_SEPARATOR() public view returns (bytes32) {
        return keccak256(abi.encode(keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"), keccak256(bytes(name)), keccak256("1"), block.chainid, address(this)));
    }
    function permit(address o, address to, uint256 v, uint256 deadline, uint8 yv, bytes32 r, bytes32 s) external {
        if (block.timestamp > deadline) revert BadPermit();
        address who = ecrecover(keccak256(abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR(), keccak256(abi.encode(PERMIT, o, to, v, nonces[o]++, deadline)))), yv, r, s);
        if (who == address(0) || who != o) revert BadPermit();
        _allowed[o][to] = v; emit Approval(o, to, v);
    }
}
