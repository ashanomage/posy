// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./RKit.sol";
// The second review's attacks on the rules leg and the feeder. Each one worked before its fix.
interface LF2 { function launchWith(ILaunchFactory.Params calldata,ILaunchFactory.Choice calldata) external payable returns(address,bytes32); function launchFee() external view returns(uint256); }
contract Shape { // a "coin" that answers whatever its owner likes, and can change its mind
  address public hook; bytes32 public poolId; address me; constructor(){hook=address(this);me=msg.sender;}
  function aim(address h,bytes32 id) external {hook=h;poolId=id;} function recipientOf(bytes32) external view returns(address){return me;} function rewardAsset() external pure returns(address){return address(0);}
}
contract Maker { // makes a rules leg and a basket by hand
  receive() external payable {}
  function over(Rulebook bk,ICompositeFactory f,address w,uint256 cap) external payable returns(address b,address g){IWrapped(w).deposit{value:0.5 ether}();g=bk.make(address(this),0,0,cap,0,cap);(b)=_mk(f,w,g,1e18);
    T(w).approve(b,type(uint256).max);uint256[] memory m=new uint256[](2);m[0]=m[1]=type(uint256).max;IComposite(b).mint(cap-1e18-1e6,address(this),m);}
  function twice(Rulebook bk,ICompositeFactory f,address w,uint256 cap) external payable returns(address b,address g){IWrapped(w).deposit{value:0.5 ether}();g=bk.make(address(this),0,0,cap,0,cap);b=_mk(f,w,g,1e18);uint256 l=Rules(g).left();Rules(g).buy{value:1}(address(this),l);
    T(w).approve(b,type(uint256).max);uint256[] memory m=new uint256[](2);m[0]=m[1]=type(uint256).max;IComposite(b).mint(cap-1e18+l,address(this),m);}
  function thin(Rulebook bk,ICompositeFactory f,address w,uint256 cap) external payable returns(address b,address g){IWrapped(w).deposit{value:0.5 ether}();g=bk.make(address(this),1 ether,0,cap,0,1e18);b=_mk(f,w,g,1e6);
    T(w).approve(b,type(uint256).max);uint256[] memory m=new uint256[](2);m[0]=m[1]=type(uint256).max;IComposite(b).mint(cap*50,address(this),m);}
  function _mk(ICompositeFactory f,address w,address g,uint256 u) private returns(address){address[] memory a=new address[](2);uint256[] memory n=new uint256[](2);(a[0],a[1])=g<w?(g,w):(w,g);n[g<w?0:1]=u;n[g<w?1:0]=1e6;T(w).approve(address(f),type(uint256).max);return f.create("M","M",a,n,g<w?1:2);}
}
contract Specks {receive() external payable {} function go(Rules g,uint256 n) external payable {for(uint256 i;i<n;i++)g.feed{value:1}();}}
interface ISl { function recipients() external view returns(address[] memory); }
contract ThiefTest is RKit {
  function rot(address s,address to) internal {(bool ok,)=s.call(abi.encodeWithSignature("rotate(address)",to));require(ok,"rotate");}
  function rec(address c) internal view returns(address){return HK2(HK).recipientOf(ILaunchToken(c).poolId());}
  function _shared() internal returns(address c,address s){PosyLauncher.Coin memory x=coin("DUO",0,0,10000,0,0);ILaunchFactory.Params memory p=x.params;p.feeRecipients=new address[](2);p.feeRecipients[0]=kid;p.feeRecipients[1]=amy;p.feeShares=new uint16[](2);p.feeShares[0]=9000;p.feeShares[1]=1000;uint fee=LF2(LF).launchFee();vm.prank(kid);(c,)=LF2(LF).launchWith{value:fee}(p,x.choice);s=rec(c);}
  function _rs(address s) internal view returns(address[] memory){return ISl(s).recipients();}
  function test_a_shape_shifting_coin_takes_nothing() public {(,,Rules g)=go(FEE,0,0,0);Feeder f=fd;
    PosyLauncher.Coin memory x=coin("SOLO",0,0,10000,0,0);ILaunchFactory.Params memory p=x.params;p.firstBuyAmount=0.1 ether;uint fee=LF2(LF).launchFee();vm.prank(kid);(address c,bytes32 id)=LF2(LF).launchWith{value:fee+0.1 ether}(p,x.choice);assertEq(rec(c),kid);
    vm.startPrank(kid);f.point(c,address(g),5000);HK2(HK).updateRecipient(id,address(f));vm.stopPrank();churn(c,50 ether);
    vm.startPrank(bob);uint h=bob.balance;Shape s=new Shape();f.point(address(s),address(g),1);s.aim(HK,id);vm.expectRevert(Feeder.NotYours.selector);f.takeBack(address(s),bob);assertEq(f.claim(bob),0);vm.stopPrank();
    assertEq(rec(c),address(f));vm.prank(kid);f.takeBack(c,kid);assertEq(rec(c),kid);assertGt(f.owed(kid),0);assertGt(f.owed(plat),0);}
  function test_a_partner_cannot_take_the_other_slot() public {(,,Rules g)=go(FEE,0,0,0);Feeder f=fd;(address c,address s)=_shared();
    vm.prank(kid);f.point(c,address(g),5000);vm.prank(amy);f.point(c,address(g),5000);vm.prank(kid);rot(s,address(f));assertEq(_rs(s)[0],address(f));vm.expectRevert(Feeder.NotYours.selector);vm.prank(amy);f.takeBack(c,bob);vm.prank(kid);f.takeBack(c,kid);assertEq(_rs(s)[0],kid);}
  function test_nor_with_a_fake_coin() public {(,,Rules g)=go(FEE,0,0,0);Feeder f=fd;(address c,address s)=_shared();Shape z=new Shape();z.aim(HK,ILaunchToken(c).poolId());vm.prank(amy);f.point(address(z),address(g),1);
    vm.startPrank(kid);f.point(c,address(g),5000);rot(s,address(f));vm.stopPrank();vm.expectRevert(Feeder.NotYours.selector);vm.prank(amy);f.takeBack(address(z),bob);assertEq(_rs(s)[0],address(f));}
  function test_taking_back_still_pays_the_basket_first() public {(,,Rules g)=go(FEE,0,0,0);Feeder f=fd;(address c,address s)=_shared();vm.startPrank(kid);f.point(c,address(g),10000);rot(s,address(f));vm.stopPrank();churn(c,50 ether);uint a=g.fedTotal();vm.prank(kid);f.takeBack(c,kid);assertGt(g.fedTotal(),a);assertEq(f.owed(kid),0);assertGt(f.owed(plat),0);}
  function test_lowering_the_share_does_not_reach_back() public {(,,Rules g)=go(FEE,0,0,0);Feeder f=fd;(address c,address s)=_shared();vm.startPrank(kid);f.point(c,address(g),10000);rot(s,address(f));vm.stopPrank();churn(c,50 ether);uint a=g.fedTotal();vm.prank(kid);f.point(c,address(g),1);assertGt(g.fedTotal(),a);assertEq(f.owed(kid),0);}
  function _try(address b,address c,Rules g,uint sh) internal returns(bool ok){try this.zapx(b,c,g,sh){ok=true;}catch{ok=false;}}
  function zapx(address b,address c,Rules g,uint sh) external {zap(b,c,g,sh,amy);}
  function test_given_units_do_not_close_a_basket() public {(address c,address b,Rules g)=go(0,0,0,0);vm.prank(kid);g.buy{value:1}(b,type(uint256).max-g.balanceOf(b));assertTrue(_try(b,c,g,1e18));assertEq(g.balanceOf(b),T(b).totalSupply());}
  function test_given_units_do_not_close_a_capped_basket() public {(address c,address b,Rules g)=go(FEE,0,14e18,0);vm.startPrank(kid);for(uint i;i<20;i++){uint l=g.left();uint v=g.cost(l);g.buy{value:v}(b,l);}vm.stopPrank();assertTrue(_try(b,c,g,4e18));assertEq(T(b).balanceOf(amy),4e18);}
  function test_leaving_with_the_leg_skipped_does_not_raise_the_fee() public {(address c,address b,Rules g)=go(FEE,0,0,0);zap(b,c,g,20e18,amy);uint n=CC(b).assets().length;uint gi=wi(b,address(g));vm.prank(amy);CC(b).redeem(20e18,amy,1<<gi,new uint256[](n));uint p=T(W).balanceOf(plat);zap(b,c,g,1e18,bob);assertApproxEqAbs(T(W).balanceOf(plat)-p,g.cost(1e18)/10,2);}
  function test_a_maker_cannot_pass_the_cap_by_hand() public {Maker m=new Maker();(address b,)=m.over{value:1 ether}(tw.book(),CF,W,100e18);assertLe(T(b).totalSupply(),100e18);Rulebook k=tw.book();(b,)=m.twice{value:1 ether}(k,CF,W,100e18);assertLe(T(b).totalSupply(),100e18);vm.expectRevert();m.thin{value:1 ether}(k,CF,W,100e18);}
  function test_specks_do_not_stretch_the_stream() public {(,,Rules g)=go(FEE,0,0,0);g.feed{value:1 ether}();skip(12 hours);g.feed{value:1}();uint e=g.streamEnd();Specks s=new Specks();uint gs=gasleft();s.go{value:1000}(g,1000);gs;assertLe(g.streamEnd(),e+1);}
}
