// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
// Posy's own way in and out, through the pool everybody can see: one signature, no allowance.
import "./Show.t.sol";
interface OT { function trade(address,uint256,uint256,address,uint256) external payable returns(uint256); }
contract TradeTest is ShowTest {
  function _b(address who,address c,uint256 v) internal returns(uint256 g,Seen memory s){vm.recordLogs();vm.prank(who);g=OT(address(o)).trade{value:v}(c,0,1,who,block.timestamp);s=seen(c);}
  function _s(address who,address c,uint256 v) internal returns(uint256 g,Seen memory s){vm.recordLogs();vm.prank(who);g=OT(address(o)).trade(c,v,1,who,block.timestamp);s=seen(c);}
  function test_trade_there_and_back_with_no_allowance() public {(address c,address k,)=against(six(),0.2 ether);uint q=qt(address(0),buyPath(c),1 ether);uint h=bob.balance;(uint g,Seen memory s)=_b(bob,c,1 ether);assertEq(g,q,"what was quoted");assertEq(h-bob.balance,1 ether);assertEq(T(c).balanceOf(bob),g);assertEq(s.n,1);assertEq(s.mkt,1);clean(c,k);
    q=qt(c,sellPath(c),g);h=bob.balance;uint a=gasleft();(uint x,Seen memory z)=_s(bob,c,g);emit log_named_uint("sell gas",a-gasleft());assertEq(x,q);assertEq(bob.balance-h,x);assertEq(T(c).balanceOf(bob),0);assertEq(z.n,1);clean(c,k);assertEq(address(o).balance,0);assertEq(T(c).balanceOf(address(o)),0);}
  function test_trade_refusals() public {(address c,,)=against(six(),0.2 ether);(uint g,)=_b(bob,c,1 ether);OT t=OT(address(o));vm.startPrank(kid);
    vm.expectRevert();t.trade(c,1e18,0,kid,block.timestamp); // has none
    vm.expectRevert(abi.encodeWithSignature("BadLaunch()"));t.trade{value:1}(c,1,0,kid,block.timestamp);vm.expectRevert(abi.encodeWithSignature("BadLaunch()"));t.trade(c,0,0,kid,block.timestamp);
    vm.expectRevert(abi.encodeWithSignature("Expired()"));t.trade{value:1 ether}(c,0,0,kid,block.timestamp-1);vm.expectRevert(abi.encodeWithSignature("NoMarket()"));t.trade{value:1 ether}(NV,0,0,kid,block.timestamp);vm.expectRevert(abi.encodeWithSignature("Unauthorized()"));t.trade{value:1 ether}(c,0,0,address(0),block.timestamp);
    vm.expectRevert();t.trade{value:1 ether}(c,0,type(uint256).max,kid,block.timestamp);vm.stopPrank();uint h=bob.balance;vm.prank(bob);vm.expectRevert();t.trade(c,g,type(uint256).max,bob,block.timestamp);assertEq(T(c).balanceOf(bob),g);assertEq(bob.balance,h);
    vm.prank(kid);vm.expectRevert();t.trade(c,g,0,kid,block.timestamp);assertEq(T(c).balanceOf(bob),g);} // nobody sells for somebody else
  function _walk(bytes32 salt,uint256 seed) internal {uint8[] memory n=new uint8[](3);(n[0],n[1],n[2])=(4,11,17);PosyLauncher.Basket memory b;b.name="W";b.symbol="W";b.shares=10e18;b.legs=new PosyLauncher.Leg[](3);for(uint i;i<3;i++){(address t,PoolKey[] memory p,,)=Legs.at(n[i]);b.legs[i]=PosyLauncher.Leg(t,p,0.2 ether,1,false,new PoolKey[][](0));}One.Launch memory l=lnch("WLK",salt);l.opening=1000 ether;l.routes=order(b.legs);vm.prank(ash);(address c,address k,)=o.launch{value:0.6 ether+1e10}(l,b);emit log_named_string("coin sorts first",c<k?"yes":"no");tol=0.9e18;
    for(uint i;i<14;i++){seed=uint(keccak256(abi.encode(seed)));uint have=T(c).balanceOf(bob);uint sup=T(c).totalSupply();
      if(have>1e18&&seed%5<2){uint v=have*(1+(seed>>8)%100)/100;if(v<1e18)v=1e18;(uint g,Seen memory s)=_s(bob,c,v);assertLe(s.n,tolN,"sell shows once");assertEq(s.liq,0);assertGt(g,0);}
      else{uint v=(uint(1e13))*(1+(seed>>8)%900)*(10**((seed>>24)%4));(uint g,Seen memory s)=_b(bob,c,v);assertLe(s.n,tolN,"buy shows once");assertEq(s.liq,0);assertGt(g,0);}
      if((seed>>50)%4==0){(address t,PoolKey[] memory p,,)=Legs.at(17);uni(kid,address(0),t,_out(p),5 ether,1);tolN=2;}else tolN=1;assertEq(T(c).totalSupply(),sup);(,,uint kept,)=d.wayOf(c);assertEq(address(d).balance,kept);assertEq(T(k).balanceOf(address(d)),0);assertEq(address(o).balance,0);assertEq(T(c).balanceOf(address(o)),0);}}
  uint256 tolN=1; function test_trade_walk_one() public {_walk(bytes32(uint256(1)),11);} function test_trade_walk_two() public {_walk(bytes32(uint256(2)),22);} function test_trade_walk_three() public {_walk(bytes32(uint256(3)),33);} function test_trade_walk_four() public {_walk(bytes32(uint256(4)),44);}
}
