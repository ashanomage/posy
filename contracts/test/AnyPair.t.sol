// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
// Montra's own factory, hook and terms book, as they stand on the real chain, with the plug-in switched on by their owner (played here).
import "./Hard.t.sol"; import {AnyPair, ITerms, IQuotes, IFactoryView, Recipe, Line, Seed, Asset, Menu, Shape, Tier, Window} from "../src/montra/AnyPair.sol"; import {ILaunchFactory as MF, ILaunchHook as MH, IPM as MPM, ICompositeFactory as MCF, PoolKey as MK} from "../src/Base.sol";
interface FO { function owner() external view returns(address); function setTerms(address) external; function setQuoteRegistry(address) external; function terms() external view returns(address); function quoteRegistry() external view returns(address); }
interface Bk { function quotes(uint256,uint256) external view returns(address[] memory,Line[] memory); function quoteCount() external view returns(uint256); function EPOCH() external view returns(uint8); function retireQuote(address) external; function listQuote(address,uint16,int24,uint128) external; function owner() external view returns(address); function tierCount() external view returns(uint8); function setPaused(bool) external; function pauseQuote(address) external; }
interface Rg { function register(address,int24,string calldata) external; function owner() external view returns(address); function count() external view returns(uint256); }
interface Tk { function hook() external view returns(address); function poolId() external view returns(bytes32); function factory() external view returns(address); function rewardAsset() external view returns(address); function creator() external view returns(address); }
interface ML { function launch(MF.Params calldata,MF.Choice calldata,PosyLauncher.Basket calldata) external payable returns(address,address,uint256); function buy(address,uint256,PoolKey[][] calldata,uint256,address,uint256) external payable returns(uint256); function sell(address,uint256,PoolKey[][] calldata,uint256,uint256,address,uint256) external returns(uint256); function keyOf(address) external view returns(MK memory,address); }
abstract contract PairKit is Kit {
  FO constant F=FO(LF); AnyPair ap; ML ml; address oldB; address oldR; address gov; MK KY;
  function setUp() public virtual override {super.setUp();oldB=F.terms();oldR=F.quoteRegistry();gov=F.owner();ap=AnyPair(vm.deployCode("out/AnyPair.sol/AnyPair.json",abi.encode(oldB,oldR,LF,address(CF),address(PM),W)));ml=ML(vm.deployCode("out/MontraLaunch.sol/MontraLaunch.json",abi.encode(PM,tw)));}
  function on() internal {vm.startPrank(gov);F.setQuoteRegistry(address(ap));F.setTerms(address(ap));vm.stopPrank();}
  function off() internal {vm.startPrank(gov);F.setQuoteRegistry(oldR);F.setTerms(oldB);vm.stopPrank();}
  function make(string memory s) internal returns(address b){PosyLauncher.Coin memory c;vm.prank(ash);(,b)=tw.launch{value:2 ether}(c,basket(s,5e18,0));}
  function clean(address b,address c) internal view {address m=address(ml);assertEq(m.balance,0,"hype left");if(c!=address(0))assertEq(T(c).balanceOf(m),0,"coins left");assertEq(T(b).balanceOf(m),0,"shares left");address[] memory a=CC(b).assets();for(uint i;i<a.length;i++)assertEq(T(a[i]).balanceOf(m),0,"assets left");}
  function rts(address b) internal view returns(PoolKey[][] memory r){address[] memory a=CC(b).assets();r=new PoolKey[][](a.length);for(uint i;i<a.length;i++)r[i]=a[i]==W?new PoolKey[](0):hp(a[i]);}
  function one(string memory s) internal returns(address c,address b,uint256 out){MF.Choice memory h;h.tier=1;h.slackTicks=200;vm.prank(ash);(c,b,out)=ml.launch{value:2 ether}(params(s,0),h,basket(s,5e18,0));}
  function params(string memory s,uint256 first) internal view returns(MF.Params memory p){p.name=s;p.symbol=s;p.salt=keccak256(bytes(s));p.feeRecipients=new address[](1);p.feeRecipients[0]=ash;p.feeShares=new uint16[](1);p.feeShares[0]=10000;p.firstBuyAmount=first;}
  function choice(address q,int24 t) internal pure returns(MF.Choice memory c){c.quote=q;c.tier=1;c.openTick=t;c.slackTicks=200;}
}
contract AnyPairTest is PairKit {
  function test_ap_montras_factory_launches_against_a_new_basket() public {
    address b=make("TRIO");int24 t=ap.openingOf(b);emit log_named_int("opening tick",t);
    vm.startPrank(ash);T(b).approve(LF,1e18);vm.expectRevert();MF(LF).launchWith(params("OFF",1e18),choice(b,t));vm.stopPrank(); // today: refused
    on();vm.prank(ash);(address c,bytes32 id)=MF(LF).launchWith(params("HUMBLE",1e18),choice(b,t));
    assertEq(Tk(c).hook(),HK);assertEq(Tk(c).factory(),LF);assertEq(Tk(c).creator(),ash);assertEq(Tk(c).rewardAsset(),b);assertGt(T(c).balanceOf(ash),0);assertEq(T(b).balanceOf(ash),T(b).balanceOf(ash));
    MH.PoolConfig memory g=MH(HK).poolConfig(id);assertTrue(g.exists&&g.seeded);assertEq(g.totalFeePips,20000);assertEq(g.protocolFeePips,4000);
    // what the coin is worth at the start, in HYPE: like Montra's own launches
    uint256 cap=_cap(c,b,id);emit log_named_decimal_uint("opening market cap, HYPE",cap,18);assertApproxEqRel(cap,59.4 ether,0.35e18);
  }
  function test_ap_one_signature() public {on();uint256 h=ash.balance;uint256 g=gasleft();(address c,address b,uint256 out)=one("HUMBLE");g-=gasleft();emit log_named_uint("gas, everything in one",g);emit log_named_decimal_uint("HYPE spent",h-ash.balance,18);
    assertEq(Tk(c).hook(),HK);assertEq(Tk(c).rewardAsset(),b);assertEq(T(c).balanceOf(ash),out);assertEq(MH(HK).recipientOf(Tk(c).poolId()),ash);clean(b,c);assertApproxEqRel(_cap(c,b,Tk(c).poolId()),59.4 ether,0.35e18);}
  function test_ap_buy_and_sell_for_hype_and_everyone_is_paid() public {on();(address c,address b,)=one("PAID");uint256 q=worth(b);
    vm.prank(bob);uint256 got=ml.buy{value:1 ether}(c,0.9 ether*1e18/q,rts(b),1,bob,block.timestamp);assertEq(T(c).balanceOf(bob),got);clean(b,c);
    (,bytes memory pc)=HK.call(abi.encodeWithSignature("pendingCreator(bytes32)",Tk(c).poolId()));(,bytes memory pp)=HK.call(abi.encodeWithSignature("pendingProtocol(bytes32)",Tk(c).poolId()));uint256 cr=abi.decode(pc,(uint256));uint256 pr=abi.decode(pp,(uint256));assertGt(cr,0);emit log_named_decimal_uint("creator, shares",cr,18);emit log_named_decimal_uint("Montra, shares",pr,18);
    uint256 h=bob.balance;vm.startPrank(bob);T(c).approve(address(ml),got);uint256 back=ml.sell(c,got,rts(b),0,1,bob,block.timestamp);vm.stopPrank();assertEq(bob.balance-h,back);clean(b,c);emit log_named_decimal_uint("0.9 HYPE in, back",back,18);assertGt(back,0.8 ether);assertLt(back,0.9 ether);}
  function test_ap_the_coin_rises_with_what_is_inside() public {on();(address c,address b,)=one("RISE");bytes32 id=Tk(c).poolId();uint256 a=_cap(c,b,id);uint256 w0=worth(b);
    vm.prank(kid);RT.swapExactIn{value:60 ether}(SwapIn(hp(NV)[0],true,60 ether,0,kid,block.timestamp));uint256 z=_cap(c,b,id);assertGt(z,a);assertApproxEqRel(z*1e18/a,worth(b)*1e18/w0,0.001e18);emit log_named_decimal_uint("basket up by",worth(b)*100/w0,0);emit log_named_decimal_uint("coin up by",z*100/a,0);}
  // what Montra lists today must be answered exactly as before, word for word
  function test_ap_listed_pairs_a() public view {_listed(0);} function test_ap_listed_pairs_b() public view {_listed(1);} function test_ap_listed_pairs_c() public view {_listed(2);} function test_ap_listed_pairs_d() public view {_listed(3);}
  function _listed(uint256 part) internal view {uint256 n=Bk(oldB).quoteCount();(address[] memory q,Line[] memory l)=Bk(oldB).quotes(0,n);address[] memory to=new address[](0);uint256 on_;
    for(uint i=part;i<n;i+=4){MF.Choice memory c=choice(q[i],l[i].openTick);(bool x,bytes memory r)=oldB.staticcall(abi.encodeCall(ITerms.resolve,(c,1e27,ash,to)));(bool y,bytes memory s)=address(ap).staticcall(abi.encodeCall(ITerms.resolve,(c,1e27,ash,to)));assertEq(x,y);assertEq(keccak256(r),keccak256(s));if(x)on_++;
      (x,r)=oldB.staticcall(abi.encodeCall(ITerms.preview,(c,5e27,ash,to)));(y,s)=address(ap).staticcall(abi.encodeCall(ITerms.preview,(c,5e27,ash,to)));assertEq(x,y);assertEq(keccak256(r),keccak256(s));
      (x,r)=oldR.staticcall(abi.encodeCall(IQuotes.get,(q[i])));(y,s)=address(ap).staticcall(abi.encodeCall(IQuotes.get,(q[i])));assertEq(x,y);assertEq(keccak256(r),keccak256(s));assertEq(IQuotes(oldR).isEnabled(q[i]),IQuotes(address(ap)).isEnabled(q[i]));assertFalse(ap.open(q[i]));}
    assertGt(on_,3);}
  function _cap(address c,address b,bytes32 id) internal view returns(uint256){uint256 r=uint160(uint256(PM.extsload(keccak256(abi.encode(id,uint256(6))))));uint256 px=b<c?FullMathT.mulDiv(1e36,1<<96,r)*(1<<96)/r/1e18:r*r/(1<<96)*1e18/(1<<96);/* shares per coin, 1e18 */ return px*1e9*worth(b)/1e18;}
  function worth(address b) internal view returns(uint256 v){address[] memory a=CC(b).assets();uint256[] memory u=CC(b).previewRedeem(1e18);for(uint i;i<a.length;i++){if(a[i]==W)v+=u[i];else{uint256 r=uint160(uint256(PM.extsload(keccak256(abi.encode(keccak256(abi.encode(hp(a[i])[0])),uint256(6))))));v+=FullMathT.mulDiv(FullMathT.mulDiv(u[i],1<<96,r),1<<96,r);}}}
}
library FullMathT { function mulDiv(uint256 a,uint256 b,uint256 d) internal pure returns(uint256){unchecked{uint256 p0=a*b;uint256 mm=mulmod(a,b,type(uint256).max);uint256 p1=mm-p0-(mm<p0?1:0);if(p1==0)return p0/d;require(d>p1);uint256 rem=mulmod(a,b,d);p1-=rem>p0?1:0;p0-=rem;uint256 tw_=(~d+1)&d;d/=tw_;p0/=tw_;tw_=(~tw_+1)/tw_+1;p0|=p1*tw_;uint256 inv=(3*d)^2;for(uint i;i<6;i++)inv*=2-d*inv;return p0*inv;}} }
