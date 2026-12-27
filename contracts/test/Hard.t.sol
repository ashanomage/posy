// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
// Tests that try to break Posy: awkward tokens, hostile callers, odd sizes. Same pinned copy of the chain.
import "./Posy.t.sol"; import {Legs} from "./Legs.sol"; import {TickMath} from "../src/lib/TickMath.sol";
interface Book { struct Quote { uint16 menuId; uint8 rail; uint8 status; int24 openTick; int24 centreTick; uint40 movedAt; uint128 pushFloor; } function menuOf(address) external view returns (bytes memory); }

/// A plain liquidity provider / swapper that a test can drive.
contract Lp {
  IPM immutable pm; constructor(IPM p){pm=p;} receive() external payable {}
  function add(PoolKey memory k,int24 lo,int24 hi,int256 liq) external payable {pm.unlock(abi.encode(true,k,lo,hi,liq,uint160(0)));}
  function swap(PoolKey memory k,bool z,int256 amt) external payable {pm.unlock(abi.encode(false,k,int24(z?int8(1):int8(0)),int24(0),amt,uint160(0)));}
  function unlockCallback(bytes calldata d) external returns(bytes memory){
    (bool isAdd,PoolKey memory k,int24 lo,int24 hi,int256 v,)=abi.decode(d,(bool,PoolKey,int24,int24,int256,uint160));int256 delta;
    if(isAdd)(delta,)=pm.modifyLiquidity(k,ModifyParams(lo,hi,v,0),"");
    else delta=pm.swap(k,SwapParams(lo==1,v,lo==1?4295128740:1461446703485210103287273052203988822378723970341),"");
    _one(k.currency0,delta>>128);_one(k.currency1,int256(int128(delta)));return "";
  }
  function _one(address c,int256 d) private {if(d>0)pm.take(c,address(this),uint256(d));else if(d<0){uint256 v=uint256(-d);if(c==address(0))pm.settle{value:v}();else{pm.sync(c);T(c).transfer(address(pm),v);pm.settle();}}}
  function run(Works b,address t) external {b.run(t);}
  function approve(address t,address s) external {T(t).approve(s,type(uint256).max);}
}
/// A token with switches: a transfer fee, a pause, and a call back into somebody during a transfer.
contract Odd {
  mapping(address=>uint256) public balanceOf; mapping(address=>mapping(address=>uint256)) public allowance; uint256 public totalSupply; uint8 public constant decimals=18; string public name="Odd"; string public symbol="ODD";
  uint256 public fee; bool public paused; address public hit; bytes public data; bool public hitOk; bool public hitTried;
  constructor(){balanceOf[msg.sender]=1e30;totalSupply=1e30;}
  function set(uint256 f,bool p) external {fee=f;paused=p;} function arm(address h,bytes calldata d) external {hit=h;data=d;}
  function approve(address s,uint256 v) external returns(bool){allowance[msg.sender][s]=v;return true;}
  function transfer(address to,uint256 v) external returns(bool){_t(msg.sender,to,v);return true;}
  function transferFrom(address f,address to,uint256 v) external returns(bool){allowance[f][msg.sender]-=v;_t(f,to,v);return true;}
  function _t(address f,address to,uint256 v) private {require(!paused,"paused");balanceOf[f]-=v;balanceOf[to]+=v-v*fee/10000;if(hit!=address(0)&&!hitTried){hitTried=true;(hitOk,)=hit.call(data);}}
}
/// Pretends to be a Montra launch whose splitter is anything it likes.
contract FakeCoin {
  IPM immutable pm; 
  address public hook; bytes32 public poolId; address public token; address public quote; address public split; uint256 public claims; uint40 public until;
  constructor(address q,IPM p){pm=p;PoolKey memory k=PoolKey(address(0),address(this),3000,60,address(0));p.initialize(k,1<<96);hook=address(this);token=address(this);quote=q;poolId=keccak256(abi.encode(k));}
  function recipientOf(bytes32) external view returns(address){return address(this);}
  function poolConfig(bytes32) external pure returns(ILaunchHook.PoolConfig memory c){c.seedLiquidity=type(uint128).max;}
  function distribute() external pure returns(uint256){return 0;} function owed(address) external view returns(uint256){return claims;} function setClaims(uint256 c) external {claims=c;}
  function collect(address,uint256) external pure returns(uint256){return 1e30;} function burn(uint256) external {}
}

contract HardTest is Kit {
  Lp lp;
  function _lp() internal {lp=new Lp(PM);vm.deal(address(lp),1000 ether);}
  function splitter(address c) internal view returns(ISplitter){return ISplitter(ILaunchHook(HK).recipientOf(ILaunchToken(c).poolId()));}
  function sqrtOf(bytes32 id) internal view returns(uint160){return uint160(uint256(PM.extsload(keccak256(abi.encode(id,uint256(6))))));}
  function pid(PoolKey memory k) internal pure returns(bytes32){return keccak256(abi.encode(k));}
  function many(uint256 n,uint256 each) internal pure returns(PosyLauncher.Basket memory b){b.name="Many";b.symbol="MANY";b.shares=1e18;b.legs=new PosyLauncher.Leg[](n);
    for(uint i;i<n;i++){(address t,PoolKey[] memory p,bool cl,)=Legs.at(i);b.legs[i]=PosyLauncher.Leg(t,p,each,1,cl,new PoolKey[][](0));}}

  // ---- sizes and kinds of tokens
  function test_fourteen_legs_with_a_coin_fit_a_block() public {
    PosyLauncher.Basket memory b=many(14,0.4 ether);b.poolHype=0.3 ether;PosyLauncher.Coin memory c=coin("FULL",0.5 ether,4000,5000,3000,2000);
    vm.prank(ash);uint g=gasleft();(address t,address k)=tw.launch{value:10 ether}(c,b);g-=gasleft();emit log_named_uint("gas, coin + 14 legs + pool",g);
    empty(t,k);assertEq(CC(k).assets().length,15);assertLt(g,20_000_000);}
  function test_eighteen_legs_refused_whole() public {uint h=ash.balance;PosyLauncher.Coin memory c;PosyLauncher.Basket memory b=many(18,0.4 ether);vm.expectRevert();vm.prank(ash);tw.launch{value:10 ether}(c,b);assertEq(ash.balance,h);}
  function test_leg_too_small_for_its_decimals_is_refused() public {PosyLauncher.Coin memory c;PosyLauncher.Basket memory b=many(3,0.001 ether);b.shares=10e18; // 0.07 USDC over 10 shares: under one USDC a share
    vm.expectRevert(abi.encodeWithSignature("BelowFloor(address)",0xb47c4C8F73F009CC0C0d3f92B388d13E293F0B65));vm.prank(ash);tw.launch{value:1 ether}(c,b);}
  function test_reward_token_missing_is_refused() public {(address t,PoolKey[] memory p,,address r)=Legs.at(4);PosyLauncher.Coin memory c;PosyLauncher.Basket memory b;b.name="R";b.symbol="R";b.shares=1e18;b.legs=new PosyLauncher.Leg[](1);b.legs[0]=PosyLauncher.Leg(t,p,0.1 ether,1,true,new PoolKey[][](0));
    vm.expectRevert(abi.encodeWithSignature("RewardNotHeld(address,address)",t,r));vm.prank(ash);tw.launch{value:1 ether}(c,b);}
  function test_coin_paired_with_a_stock_pays_stock_into_the_basket() public {
    PosyLauncher.Coin memory c=coin("NVC",0.3 ether,5000,5000,5000,0);c.choice.quote=NV;c.quotePath=hp(NV);c.choice.openTick=_open(NV);
    vm.prank(ash);(address t,address b)=tw.launch{value:2 ether}(c,basket("NVB",5e18,0.2 ether));empty(t,b);
    uint i=wi(b,NV);uint a=CC(b).previewRedeem(1e18)[i];
    deal(NV,bob,5 ether);bool z=NV<t;PoolKey memory k=PoolKey(z?NV:t,z?t:NV,0x800000,200,HK);vm.startPrank(bob);T(NV).approve(address(RT),5 ether);RT.swapExactIn(SwapIn(k,z,2 ether,0,bob,block.timestamp));vm.stopPrank();
    T(t).distribute();skip(3601);CC(b).harvest(CC(b).claimMask());assertGt(CC(b).previewRedeem(1e18)[i],a);assertEq(splitter(t).quote(),NV);}
  function _open(address q) internal view returns(int24 t){(bool ok,bytes memory r)=0xc2085DbDFf6b356ed3ACDe98348cf76b5f7A4cC3.staticcall(abi.encodeWithSignature("quote(address)",q));require(ok);
    // the line is a static struct: menuId, railId, openTick, ...; take the word that a launch is opened at
    for(uint i;i<r.length/32;i++){int256 w;assembly{w:=mload(add(add(r,32),mul(i,32)))}if(w>10000||w<-10000)if(w<887272&&w>-887272)return int24(w);}revert("no line");}
  function test_stock_pair_burns_in_stock() public {PosyLauncher.Coin memory c=coin("NVX",0.3 ether,0,2000,0,8000);c.choice.quote=NV;c.quotePath=hp(NV);c.choice.openTick=_open(NV);PosyLauncher.Basket memory b;
    vm.prank(ash);(address t,)=tw.launch{value:1 ether}(c,b);deal(NV,bob,5 ether);bool z=NV<t;vm.startPrank(bob);T(NV).approve(address(RT),5 ether);RT.swapExactIn(SwapIn(PoolKey(z?NV:t,z?t:NV,0x800000,200,HK),z,1 ether,0,bob,block.timestamp));vm.stopPrank();
    skip(1300);uint s=T(t).totalSupply();(uint used,uint out)=bn.run(t);assertGt(used,0);assertEq(s-T(t).totalSupply(),out);assertEq(T(NV).balanceOf(address(bn)),pot(t));}

  // ---- awkward tokens
  function _odd() internal returns(Odd o,PoolKey memory k){_lp();o=new Odd();o.transfer(address(lp),1e27);k=PoolKey(address(0),address(o),3000,60,address(0));PM.initialize(k,TickMath.getSqrtPriceAtTick(0));lp.add(k,-60000,60000,100e18);}
  function _oddBasket(Odd o,PoolKey memory k) internal pure returns(PosyLauncher.Basket memory b){b=basket("ODDB",5e18,0.1 ether);b.legs[0].token=address(o);b.legs[0].path=new PoolKey[](1);b.legs[0].path[0]=k;}
  function test_plain_odd_token_works() public {(Odd o,PoolKey memory k)=_odd();PosyLauncher.Coin memory c;vm.prank(ash);(,address b)=tw.launch{value:2 ether}(c,_oddBasket(o,k));empty(address(0),b);}
  function test_taxed_token_refused_by_name() public {(Odd o,PoolKey memory k)=_odd();o.set(100,false);PosyLauncher.Coin memory c;PosyLauncher.Basket memory b=_oddBasket(o,k);vm.expectRevert(abi.encodeWithSignature("Inexact(address)",address(o)));vm.prank(ash);tw.launch{value:2 ether}(c,b);}
  function test_paused_token_refused() public {(Odd o,PoolKey memory k)=_odd();o.set(0,true);PosyLauncher.Coin memory c;PosyLauncher.Basket memory b=_oddBasket(o,k);uint h=ash.balance;vm.expectRevert();vm.prank(ash);tw.launch{value:2 ether}(c,b);assertEq(ash.balance,h);}
  function test_token_calling_back_in_gets_nothing() public {(Odd o,PoolKey memory k)=_odd();PosyLauncher.Coin memory c;PosyLauncher.Basket memory e=basket("STEAL",1e18,0);
    o.arm(address(tw),abi.encodeCall(tw.launch,(c,e)));vm.prank(ash);(,address b)=tw.launch{value:2 ether}(c,_oddBasket(o,k));assertTrue(o.hitTried());assertFalse(o.hitOk());empty(address(0),b);}
  function test_same_token_twice_refused() public {PosyLauncher.Coin memory c;PosyLauncher.Basket memory b=basket("D",2e18,0);b.legs[1]=b.legs[0];vm.expectRevert(abi.encodeWithSignature("BadAssets()"));vm.prank(ash);tw.launch{value:2 ether}(c,b);}
  function test_path_to_the_wrong_token_refused() public {PosyLauncher.Coin memory c;PosyLauncher.Basket memory b=basket("D",2e18,0);b.legs[1].path=hp(NV);vm.expectRevert(abi.encodeWithSelector(PosyLauncher.BadLeg.selector,1));vm.prank(ash);tw.launch{value:2 ether}(c,b);
    b=basket("D",2e18,0);b.legs[1].path=new PoolKey[](0);vm.expectRevert(abi.encodeWithSelector(PosyLauncher.NoPath.selector,SP));vm.prank(ash);tw.launch{value:2 ether}(c,b);}

  // ---- money in, money out
  function test_too_little_hype_says_how_much() public {vm.expectRevert(abi.encodeWithSelector(PosyLauncher.NeedMoreHype.selector,1 ether,1.4 ether));vm.prank(ash);tw.launch{value:1 ether}(coin("TWN",0.5 ether,4000,5000,3000,2000),basket("TWNB",10e18,0.3 ether));}
  function test_slipped_leg_undoes_everything() public {PosyLauncher.Basket memory b=basket("S",2e18,0);b.legs[1].minOut=1e30;uint h=ash.balance;vm.expectPartialRevert(PosyLauncher.TooLittle.selector);vm.prank(ash);tw.launch{value:2 ether}(coin("S",0.1 ether,5000,10000,0,0),b);assertEq(ash.balance,h);}
  function test_platform_can_launch_too() public {vm.deal(plat,10 ether);vm.prank(plat);(address c,address b)=tw.launch{value:3 ether}(coin("OWN",0.5 ether,4000,5000,3000,2000),basket("OWNB",10e18,0.3 ether));empty(c,b);churn(c,5 ether);ISplitter s=splitter(c);s.distribute();assertApproxEqRel(s.owed(plat)*1800,s.owed(address(bn))*5500,0.001e18);
    PosyLauncher.Basket memory n;PosyLauncher.Coin memory o=coin("ONE",0.1 ether,0,10000,0,0);o.params.salt=bytes32(uint256(1));vm.prank(plat);(c,)=tw.launch{value:1 ether}(o,n);assertEq(address(splitter(c)),plat);}

  // ---- the basket pool
  function test_locker_always_holds_what_it_owes() public {(,address b)=_launch();PoolKey memory k=lk.keyOf(b);uint seed=7;
    for(uint i;i<30;i++){seed=uint(keccak256(abi.encode(seed)));if(seed%3!=0){uint v=0.001 ether+seed%0.3 ether;vm.prank(amy);RT.swapExactIn{value:v}(SwapIn(k,true,uint128(v),0,amy,block.timestamp));}
      else{uint h=T(b).balanceOf(amy)/2;if(h>0){vm.startPrank(amy);T(b).approve(address(RT),h);RT.swapExactIn(SwapIn(k,false,uint128(h),0,amy,block.timestamp));vm.stopPrank();}}
      if(i%7==0)lk.collect(b);if(i==15){vm.prank(ash);lk.claim(b,ash);}
      assertGe(address(lk).balance,lk.owed(ash,address(0))+lk.owed(plat,address(0)));assertGe(T(b).balanceOf(address(lk)),lk.owed(ash,b)+lk.owed(plat,b));}
    address[] memory bs=new address[](1);bs[0]=b;uint q=ash.balance;vm.prank(ash);lk.claimMany(bs,ash);assertGt(ash.balance,q);assertEq(lk.owed(ash,address(0)),0);vm.prank(plat);lk.claimMany(bs,plat);assertLt(address(lk).balance,10);assertLt(T(b).balanceOf(address(lk)),10);}
  function test_pool_still_trades_after_a_twenty_fold_move() public {(,address b)=_launch();PoolKey memory k=lk.keyOf(b);uint160 p=sqrtOf(pid(k));vm.prank(amy);RT.swapExactIn{value:2 ether}(SwapIn(k,true,2 ether,0,amy,block.timestamp));uint160 n=sqrtOf(pid(k));assertLt(uint(n)*4,uint(p));emit log_named_uint("price moved, times",uint(p)*uint(p)/uint(n)/uint(n));
    vm.prank(amy);assertGt(RT.swapExactIn{value:0.1 ether}(SwapIn(k,true,0.1 ether,0,amy,block.timestamp)),0);(uint h,)=lk.collect(b);assertApproxEqRel(h,0.021 ether,0.02e18);}
  function test_wall_of_hype_in_front_of_the_pool_is_sold_into() public {
    uint snap=vm.snapshotState();(,address b)=_launch();uint160 fair=sqrtOf(pid(lk.keyOf(b)));vm.revertToState(snap);_lp();
    PoolKey memory k=PoolKey(address(0),b,10000,200,address(0));int24 ft=(TickMath.getTickAtSqrtPrice(fair)/200)*200;PM.initialize(k,TickMath.getSqrtPriceAtTick(ft-2000));lp.add{value:0}(k,ft-1000,ft-800,0.01e18);
    uint h=ash.balance;vm.prank(ash);(address c,address b2)=tw.launch{value:3 ether}(coin("TWN",0.5 ether,4000,5000,3000,2000),basket("TWNB",10e18,0.3 ether));assertEq(b2,b);empty(c,b);assertEq(sqrtOf(pid(k)),fair);assertLe(h-ash.balance,1.4 ether);}
  function test_wall_too_deep_to_clear_refuses_the_launch() public {
    uint snap=vm.snapshotState();(,address b)=_launch();uint160 fair=sqrtOf(pid(lk.keyOf(b)));vm.revertToState(snap);_lp();
    PoolKey memory k=PoolKey(address(0),b,10000,200,address(0));int24 ft=(TickMath.getTickAtSqrtPrice(fair)/200)*200;PM.initialize(k,TickMath.getSqrtPriceAtTick(ft-2000));lp.add(k,ft-1000,ft-800,1000e18);
    uint h=ash.balance;vm.expectRevert(BasketLocker.PoolTaken.selector);vm.prank(ash);tw.launch{value:3 ether}(coin("TWN",0.5 ether,4000,5000,3000,2000),basket("TWNB",10e18,0.3 ether));assertEq(ash.balance,h);}
  function test_only_the_launcher_opens_pools() public {(,address b)=_launch();vm.expectRevert(Base.Unauthorized.selector);vm.prank(ash);lk.open{value:1 ether}(b,ash,1,1e18,ash);}
  function test_creator_can_hand_on_fees_not_liquidity() public {(,address b)=_launch();vm.prank(ash);lk.moveCreator(b,bob);vm.prank(amy);RT.swapExactIn{value:0.1 ether}(SwapIn(lk.keyOf(b),true,0.1 ether,0,amy,block.timestamp));lk.collect(b);assertGt(lk.owed(bob,address(0)),0);assertEq(lk.owed(ash,address(0)),0);}

  // ---- the burn
  function test_borrowed_depth_does_not_enlarge_the_burn() public {(address c,)=_launch();churn(c,60 ether);bytes32 id=ILaunchToken(c).poolId();_lp();
    // stand right at the edge of a range, fill it with depth for one moment, and hope the burn overshoots it
    int24 t=TickMath.getTickAtSqrtPrice(sqrtOf(id));int24 lo=(t/200)*200;if(t<0&&lo>t)lo-=200;vm.startPrank(bob);uint g=RT.swapExactIn{value:2 ether}(SwapIn(ck(c),true,2 ether,0,bob,block.timestamp));T(c).transfer(address(lp),g);vm.stopPrank();
    t=TickMath.getTickAtSqrtPrice(sqrtOf(id));lo=(t/200)*200;uint160 a=sqrtOf(id);lp.add(ck(c),lo-200,lo+200,1e21);skip(1300);(uint u,)=bn.run(c);assertGt(u,0);uint160 z=sqrtOf(id);assertGe(uint(z)*10000,uint(a)*9974);}
  function test_burn_waits_out_the_anti_snipe_window() public {PosyLauncher.Coin memory c=coin("WND",0.2 ether,0,2000,0,8000);c.choice.window=5;PosyLauncher.Basket memory b;vm.prank(ash);(address t,)=tw.launch{value:1 ether}(c,b);uint end=block.timestamp+300;
    vm.prank(bob);RT.swapExactIn{value:1 ether}(SwapIn(ck(t),true,1 ether,0,bob,block.timestamp));skip(100);vm.expectRevert(abi.encodeWithSelector(Works.TooSoon.selector,end));bn.run(t);skip(300);(uint u,)=bn.run(t);assertGt(u,0);}
  function test_burn_drains_the_pot_over_time_and_keeps_its_books() public {(address c,)=_launch();churn(c,30 ether);uint tot;uint sup=T(c).totalSupply();skip(61);for(uint i;i<12;i++){(uint u,uint o)=bn.run(c);tot+=u;sup-=o;assertEq(T(c).totalSupply(),sup);assertEq(address(bn).balance,pot(c));skip(61);}(,,,,,,,uint sp,)=bn.jobs(c);assertEq(sp,tot);assertLt(pot(c),1000);}
  function test_fake_coin_cannot_touch_other_pots() public {(address c,)=_launch();churn(c,60 ether);skip(61);bn.run(c);uint p=address(bn).balance;assertGt(p,0);FakeCoin f=new FakeCoin(address(0),PM);f.setClaims(1 ether);vm.expectRevert(Works.NotOurs.selector);bn.run(address(f));vm.expectRevert(Works.NotOurs.selector);bn.raise(address(f));vm.expectRevert(Works.NotOurs.selector);bn.cashIn(address(f),1,0,kid);vm.expectRevert(Base.Unauthorized.selector);bn.watch(address(f),address(f),5000);assertEq(address(bn).balance,p);}
  function test_nobody_calls_the_callbacks() public {vm.expectRevert(Base.Unauthorized.selector);bn.unlockCallback("");vm.expectRevert(Base.Unauthorized.selector);tw.unlockCallback("");vm.expectRevert(Base.Unauthorized.selector);lk.unlockCallback("");}

  // ---- baskets of baskets
  function test_three_levels_deep() public {(,address a)=_launch();PosyLauncher.Coin memory n;PosyLauncher.Basket memory p=basket("L2",2e18,0.1 ether);p.legs[0]=PosyLauncher.Leg(a,new PoolKey[](1),0.03 ether,1,false,new PoolKey[][](0));p.legs[0].path[0]=lk.keyOf(a);vm.prank(kid);(,address m)=tw.launch{value:2 ether}(n,p);
    PosyLauncher.Basket memory q=basket("L3",2e18,0.1 ether);q.legs[0]=PosyLauncher.Leg(m,new PoolKey[](1),0.02 ether,1,false,new PoolKey[][](0));q.legs[0].path[0]=lk.keyOf(m);vm.prank(amy);(,address top)=tw.launch{value:2 ether}(n,q);empty(address(0),top);assertGt(T(m).balanceOf(top),0);
    uint s=T(top).balanceOf(amy);uint x=T(m).balanceOf(amy);vm.prank(amy);CC(top).redeem(s,amy,0,new uint256[](3));assertGt(T(m).balanceOf(amy),x);}
}

contract FuzzTest is Kit {
  function splitter(address c) internal view returns(ISplitter){return ISplitter(ILaunchHook(HK).recipientOf(ILaunchToken(c).poolId()));}
  function testFuzz_any_split_adds_up(uint16 x,uint16 y,uint96 first) public {x=uint16(bound(x,0,10000));y=uint16(bound(y,0,10000-x));uint f=bound(first,0.01 ether,20 ether);uint16 z=10000-x-y;
    PosyLauncher.Basket memory b;vm.prank(ash);(address c,)=tw.launch{value:f+1 ether}(coin("FZ",f,0,x,y,z),b);empty(c,address(0));churn(c,3 ether);ISplitter s=splitter(c);
    if(address(s).code.length==0)return;uint got=s.distribute();uint sum=s.owed(ash)+s.owed(plat)+s.owed(address(bn))+s.owed(address(1))+s.owed(c);assertApproxEqAbs(sum,got,4);assertGe(s.owed(plat)*10000,got*1000-10000);assertLe(s.owed(plat)*10000,got*1004);}
  function testFuzz_any_size_leaves_nothing_behind(uint96 sh,uint96 ph,uint96 lh,uint16 tb,uint96 first) public {
    PosyLauncher.Basket memory b=basket("FZB",bound(sh,1e18,1e24),0);uint l=bound(lh,0.001 ether,2 ether);for(uint i;i<3;i++)b.legs[i].hype=l;b.poolHype=bound(ph,0.001 ether,5 ether);
    uint f=bound(first,0.01 ether,10 ether);uint h=ash.balance;vm.prank(ash);(address c,address k)=tw.launch{value:40 ether}(coin("FZC",f,uint16(bound(tb,1,10000)),5000,3000,2000),b);empty(c,k);
    assertLe(h-ash.balance,f+3*l+b.poolHype);assertEq(address(lk).balance,0);assertEq(T(k).balanceOf(address(lk)),0);
    uint held;for(uint i;i<CC(k).assets().length;i++)held+=CC(k).previewRedeem(1e18)[i]>0?1:0;assertEq(held,4);}
}
