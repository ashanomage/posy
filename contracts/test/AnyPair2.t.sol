// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
// Trying to break the plug-in: switched off, overruled, fed fakes, and prices pushed around.
import "./AnyPair.t.sol";
library Q2 {}
interface MkC { function create(string calldata,string calldata,address[] calldata,uint256[] calldata,uint256) external returns(address); }
/// Says it is a Montra launch, and points at a real pool that is not its own.
contract Liar is Odd { address public hook; bytes32 public poolId; constructor(address h,bytes32 p){hook=h;poolId=p;} }
contract AnyPairHardTest is PairKit {
  function _go(address b,uint256 first,uint24 slack,int24 t) internal returns(address c){MF.Choice memory h=choice(b,t);h.slackTicks=slack;vm.startPrank(ash);T(b).approve(LF,type(uint256).max);(c,)=MF(LF).launchWith(params(string(abi.encodePacked("C",vm.toString(first))),first),h);vm.stopPrank();}
  function _mix(address x,uint256 v) internal returns(address b){(address[] memory a,uint256[] memory u)=(new address[](2),new uint256[](2));(a[0],a[1])=x<W?(x,W):(W,x);uint256 e1=1 ether;(u[0],u[1])=x<W?(v,e1):(e1,v);vm.deal(address(this),10 ether);IWrapped(W).deposit{value:2 ether}();T(W).approve(address(CF),2 ether);T(x).approve(address(CF),v);b=MkC(address(CF)).create("MIX","MIX",a,u,0);T(b).transfer(ash,T(b).balanceOf(address(this)));}
  function test_ap_switched_off_is_as_before_and_coins_go_on() public {on();(address c,address b,)=one("LIVE");off();
    vm.expectRevert();vm.prank(ash);ml.launch{value:2 ether}(params("NOPE",0),choice(address(0),0),basket("NOPE",5e18,0)); // no more of them
    uint256 q=worthOf(b);vm.prank(bob);uint256 got=ml.buy{value:0.5 ether}(c,0.45 ether*1e18/q,rts(b),1,bob,block.timestamp);vm.startPrank(bob);T(c).approve(address(ml),got);assertGt(ml.sell(c,got,rts(b),0,1,bob,block.timestamp),0.38 ether);vm.stopPrank();} // the ones there are trade on
  function worthOf(address b) internal view returns(uint256 v){address[] memory a=CC(b).assets();uint256[] memory u=CC(b).previewRedeem(1e18);for(uint i;i<a.length;i++){if(a[i]==W)v+=u[i];else{uint256 r=uint160(uint256(PM.extsload(keccak256(abi.encode(keccak256(abi.encode(hp(a[i])[0])),uint256(6))))));v+=FullMathT.mulDiv(FullMathT.mulDiv(u[i],1<<96,r),1<<96,r);}}}
  function test_ap_montra_can_overrule_one_basket() public {address b=make("BANNED");int24 t=ap.openingOf(b);on();assertTrue(ap.open(b));_go(b,0,200,t);
    address ro=Rg(oldR).owner();vm.prank(ro);Rg(oldR).register(b,200,"BANNED");address bo=Bk(oldB).owner();vm.startPrank(bo);Bk(oldB).listQuote(b,0,t,0);Bk(oldB).pauseQuote(b);vm.stopPrank();assertFalse(ap.open(b));
    vm.expectRevert(abi.encodeWithSignature("QuotePaused()"));vm.prank(ash);MF(LF).launchWith(params("AGAIN",0),choice(b,t));}
  function test_ap_montra_can_pause_everything_at_once() public {address b=make("P");int24 t=ap.openingOf(b);on();address bo=Bk(oldB).owner();vm.prank(bo);Bk(oldB).setPaused(true);vm.expectRevert(abi.encodeWithSignature("BookPaused()"));vm.prank(ash);MF(LF).launchWith(params("P1",0),choice(b,t));}
  function test_ap_fakes_and_strangers_are_refused() public {on();Odd o=new Odd();address b=_mix(address(o),1e18);vm.expectRevert(abi.encodeWithSelector(AnyPair.NoPrice.selector,address(o)));ap.openingOf(b);
    vm.expectRevert();vm.prank(ash);MF(LF).launchWith(params("ODD",0),choice(b,150000)); // a basket with a token nobody prices
    Liar l=new Liar(HK,_id());address f=_mix(address(l),1e18);vm.expectRevert(abi.encodeWithSelector(AnyPair.NoPrice.selector,address(l)));ap.openingOf(f); // somebody else's pool
    Liar m=new Liar(address(o),_id());address g=_mix(address(m),1e18);vm.expectRevert(abi.encodeWithSelector(AnyPair.NoPrice.selector,address(m)));ap.openingOf(g); // somebody else's hook
    assertFalse(ap.isEnabled(address(o)));assertFalse(ap.isEnabled(address(this)));assertFalse(ap.isEnabled(address(0xdead)));vm.expectRevert(abi.encodeWithSignature("NotListed()"));vm.prank(ash);MF(LF).launchWith(params("O",0),choice(address(o),150000));}
  function _id() internal view returns(bytes32){return Tk(0x063F7Cc5339f92a5FD7BaF3D22233044FdA1F327).poolId();}
  function test_ap_the_rules_leg_is_refused() public {on();PosyLauncher.Coin memory c;PosyLauncher.Basket memory b=basket("RULED",5e18,0);b.rule=PosyLauncher.Rule(true,0.001 ether,3000,0,0);vm.prank(ash);(,address k)=tw.launch{value:2 ether}(c,b);vm.expectRevert();ap.openingOf(k);}
  function test_ap_coins_launched_on_montra_and_baskets_inside() public {on();
    PosyLauncher.Basket memory no;vm.prank(ash);(address s,)=tw.launch{value:1 ether}(coin("SOLO",0.5 ether,0,10000,0,0),no); // an ordinary Montra coin, listed nowhere
    vm.startPrank(ash);T(s).transfer(address(this),T(s).balanceOf(ash)/2);vm.stopPrank();uint256 v=T(s).balanceOf(address(this));address b=_mix(s,v);int24 t=ap.openingOf(b);uint256 r=uint160(uint256(PM.extsload(keccak256(abi.encode(Tk(s).poolId(),uint256(6))))));uint256 val=1 ether+FullMathT.mulDiv(FullMathT.mulDiv(v,1<<96,r),1<<96,r);
    assertApproxEqRel(_capIn(t)*val/1e18,59.4 ether,0.02e18);_go(b,1e17,0,t); // 1 HYPE and some SOLO
    address d=make("IN");vm.prank(ash);T(d).transfer(address(this),1e18);address e=_mix(d,1e18);uint256 vv=1 ether+worthOf(d);assertApproxEqRel(_capIn(ap.openingOf(e))*vv/1e18,59.4 ether,0.35e18);_go(e,2e17,0,ap.openingOf(e));}
  /// The opening cap in shares that a tick stands for: a billion coins over 1.0001^t.
  function _capIn(int24 t) internal pure returns(uint256){uint256 r=TickMath.getSqrtPriceAtTick(t);return FullMathT.mulDiv(FullMathT.mulDiv(1e27,1<<96,r),1<<96,r);}
  function test_ap_a_moved_price_does_not_catch_the_launcher() public {on();address b=make("MOVE");int24 t=ap.openingOf(b);address x=oldB;Line memory l=ITerms(x).quote(NV);int24[] memory to=new int24[](1);to[0]=l.openTick+4000;l.openTick+=4000;vm.mockCall(x,abi.encodeCall(ITerms.quote,(NV)),abi.encode(l));int24 n=ap.openingOf(b);assertGt(n,t+200);
    vm.expectRevert(abi.encodeWithSelector(AnyPair.OpeningMoved.selector,n));vm.prank(ash);MF(LF).launchWith(params("M",0),choice(b,t));_go(b,0,200,n);}
  function test_ap_preview_is_what_happens() public {on();address b=make("PRE");int24 t=ap.openingOf(b);_pre(b,t,1e27);_pre(b,t,1e26);_pre(b,t,1e28);_pre(b,t,1e30);_pre(b,t,1e40);}
  function _pre(address b,int24 t,uint256 sup) private {MF.Choice memory c=choice(b,t);address[] memory to=new address[](0);MF.Params memory p=params(vm.toString(sup),0);p.supply=sup;
    try ap.preview(c,sup,ash,to) returns(Recipe memory r,int24 st,Seed memory sd){assertEq(r.quote,b);vm.prank(ash);(address k,bytes32 id)=MF(LF).launchWith(p,c);_same(MH(HK).poolConfig(id),b<k,st,sd);}
    catch(bytes memory e){assertTrue(sup<1e27||sup>1e33,"refused what is offered");vm.expectRevert(e);vm.prank(ash);MF(LF).launchWith(p,c);}}
  function _same(MH.PoolConfig memory g,bool first,int24 st,Seed memory sd) private pure {assertEq(first?g.seedTickUpper:-g.seedTickLower,st,"start");assertApproxEqRel(uint256(g.seedLiquidity),uint256(sd.liquidity),1e12,"liquidity");}
  function test_ap_nothing_can_be_changed_through_it() public {on();address bo=Bk(oldB).owner();vm.startPrank(bo);vm.expectRevert();Bk(address(ap)).setPaused(true);vm.expectRevert();Bk(address(ap)).listQuote(ash,0,0,0);vm.stopPrank();assertEq(Bk(address(ap)).EPOCH(),Bk(oldB).EPOCH());assertEq(Bk(address(ap)).tierCount(),Bk(oldB).tierCount());}
  function test_ap_launcher_keeps_to_its_owner() public {on();(address c,address b,)=one("MINE");PoolKey[][] memory r=rts(b);
    vm.prank(kid);vm.expectRevert();ml.sell(c,1e18,r,0,0,kid,block.timestamp); // nothing to sell, no allowance
    vm.prank(ash);T(c).approve(address(ml),type(uint256).max);vm.prank(kid);vm.expectRevert();ml.sell(c,1e18,r,0,0,kid,block.timestamp); // somebody else's allowance
    vm.expectRevert(abi.encodeWithSignature("Expired()"));vm.prank(bob);ml.buy{value:1 ether}(c,1e17,r,0,bob,block.timestamp-1);vm.expectRevert();vm.prank(bob);ml.buy{value:0.2 ether}(c,1e17,r,type(uint256).max,bob,block.timestamp);
    vm.expectRevert();vm.prank(bob);ml.buy{value:1 ether}(0x063F7Cc5339f92a5FD7BaF3D22233044FdA1F327,1e17,r,0,bob,block.timestamp); // paired with HYPE, not a basket
    vm.expectRevert(abi.encodeWithSignature("Unauthorized()"));(bool ok,)=address(ml).call(abi.encodeWithSignature("unlockCallback(bytes)",""));ok;
    MF.Params memory p=params("NR",0);p.feeRecipients=new address[](0);p.feeShares=new uint16[](0);vm.expectRevert(abi.encodeWithSignature("BadLaunch()"));vm.prank(ash);ml.launch{value:2 ether}(p,choice(address(0),0),basket("NR",5e18,0));}
  function test_ap_same_words_by_two_people_are_two_coins() public {on();MF.Choice memory h=choice(address(0),0);vm.prank(ash);(address x,,)=ml.launch{value:2 ether}(params("SAME",0),h,basket("SAME",5e18,0));vm.prank(kid);(address y,,)=ml.launch{value:2 ether}(params("SAME",0),h,basket("SAME",5e18,0));assertTrue(x!=y);assertEq(Tk(x).creator(),address(ml));}
}
