// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./Base.sol";
import {One} from "./One.sol";
import {PosyLauncher} from "./PosyLauncher.sol";
import {Steward, IOne} from "./Steward.sol";

/// @notice Launches a coin with a fee plan the steward keeps, in one signature. It holds nothing between two launches and has no rights
///         anywhere: whatever the launch gives back goes straight to whoever launched.
contract Start is Base {
    One public immutable one;
    Steward public immutable steward;
    event Started(address indexed coin, address indexed creator);
    error NotYours();
    /// Makes the steward too, so both take one signature.
    constructor(One _one, address judge) { one = _one; steward = new Steward(_one.pm(), IOne(address(_one)), judge); }
    receive() external payable {}
    /// The salt begins with the launcher's own address, so that nobody who sees the launch coming can take the coin's address first.
    function launch(One.Launch calldata l, PosyLauncher.Basket calldata basket, Steward.Plan calldata plan) external payable lock returns (address coin, address pair, uint256 out) {
        if (address(bytes20(l.salt)) != msg.sender) revert NotYours();
        (coin, pair, out) = one.launch{value: msg.value}(l, basket); steward.join(coin, msg.sender, plan); one.moveOwner(coin, steward.purseOf(coin));
        if (l.pair == address(0)) { for (uint256 i; i < basket.legs.length; ++i) _send(basket.legs[i].token, msg.sender, _bal(basket.legs[i].token)); if (basket.poolHype != 0) one.maker().locker().moveCreator(pair, msg.sender); }
        _send(coin, msg.sender, _bal(coin)); _send(pair, msg.sender, _bal(pair)); _send(address(0), msg.sender, address(this).balance); emit Started(coin, msg.sender);
    }
}
