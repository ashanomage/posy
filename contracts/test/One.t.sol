// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
// One coin, one market, against many tokens at once.
import "./Nest.t.sol";
import {FullMath} from "../src/lib/FullMath.sol";
interface T2 { function transferFrom(address,address,uint256) external returns(bool); function allowance(address,address) external view returns(uint256); }
contract OneTest is NestTest {
  One o; function setUp() public virtual override {super.setUp();address at=vm.computeCreateAddress(address(this),vm.getNonce(address(this)));o=One(payable(vm.deployCode("out/One.sol/One.json",abi.encode(PM,tw,plat,mine(at)))));assertEq(address(o),at);}
  /// The salt that puts the door where Uniswap reads the right permissions from its address.
  function mine(address by) internal view returns(bytes32 s){bytes32 h=keccak256(abi.encodePacked(vm.getCode("out/Door.sol/Door.json"),abi.encode(PM,W)));assembly{let p:=mload(0x40)mstore(p,or(shl(248,0xff),shl(88,by)))mstore(add(p,53),h)for{}1{s:=add(s,1)}{mstore(add(p,21),s)if eq(and(keccak256(p,85),0x3fff),0x28CC){break}}}}
  function px(PoolKey memory k) internal view returns(uint256){return uint160(uint256(PM.extsload(keccak256(abi.encode(keccak256(abi.encode(k)),uint256(6))))));}
  function lnch(string memory s,bytes32 salt) internal pure returns(One.Launch memory l){l.name=s;l.symbol=s;l.supply=1e27;l.salt=salt;l.fee=30000;l.opening=500e18;}
  function legsOf(address x) internal view returns(PosyLauncher.Basket memory b){b.name="SIX";b.symbol="SIX";b.shares=10e18;b.legs=new PosyLauncher.Leg[](3);b.legs[0]=PosyLauncher.Leg(NV,hp(NV),0.4 ether,1,false,new PoolKey[][](0));b.legs[1]=PosyLauncher.Leg(SP,hp(SP),0.4 ether,1,false,new PoolKey[][](0));b.legs[2]=PosyLauncher.Leg(x,one(ck(x)),0.4 ether,1,false,new PoolKey[][](0));}
  function other() internal returns(address c){PosyLauncher.Basket memory b;vm.prank(kid);(c,)=tw.launch{value:3 ether}(coin("HERM",1 ether,0,10000,0,0),b);vm.warp(block.timestamp+5);}
  function go() internal returns(address c,address k,address x){x=other();vm.prank(ash);(c,k,)=o.launch{value:1.2 ether}(lnch("HUM",bytes32(uint256(1))),legsOf(x));}
  /// whole supply in HYPE: the coin's price in the composite, times what a share holds at the pools' prices
  function cap(address c,address k,address x) internal view returns(uint256){PoolKey memory p=o.keyOf(c);uint256 s=px(p);uint256 sh=p.currency0==c?FullMathT.m(FullMathT.m(1e27,s,1<<96),s,1<<96):FullMathT.m(FullMathT.m(1e27,1<<96,s),1<<96,s);address[] memory a=CC(k).assets();uint256[] memory g=CC(k).previewRedeem(1e18);uint256 v;for(uint i;i<a.length;i++)v+=at(a[i]==x?ck(x):hp(a[i])[0],g[i]);return sh*v/1e18;}
  function rts(address k,address x) internal view returns(PoolKey[][] memory r){address[] memory a=CC(k).assets();r=new PoolKey[][](a.length);for(uint i;i<a.length;i++)r[i]=a[i]==x?one(ck(x)):hp(a[i]);}
  function none(address c,address k,address x) internal view {assertEq(address(o).balance,0);assertEq(address(tw).balance,0);address[4] memory t=[c,x,NV,SP];for(uint i;i<4;i++){assertEq(T(t[i]).balanceOf(address(o)),0);if(i>0)assertEq(T(t[i]).balanceOf(address(tw)),0);}assertEq(T(k).balanceOf(address(tw)),0);}

  function test_one_launch() public {uint h=ash.balance;(address c,address k,address x)=go();none(c,k,x);assertTrue(CF.isComposite(k));assertEq(CC(k).assets().length,3);emit log_named_decimal_uint("cost",h-ash.balance,18);emit log_named_decimal_uint("creator holds, % of supply",T(c).balanceOf(ash)*100/1e9,18);emit log_named_decimal_uint("mcap in HYPE",cap(c,k,x),18);assertGt(T(c).balanceOf(ash),0);assertEq(T(k).balanceOf(address(o)),0);assertGt(T(c).balanceOf(address(PM)),0.9e27);}
  function test_one_mcap_follows_what_it_is_paired_with() public {(address c,address k,address x)=go();uint a=cap(c,k,x);uint p0=at(ck(x),1e24);uint pr=px(o.keyOf(c));
    vm.prank(amy);RT.swapExactIn{value:30 ether}(SwapIn(ck(x),true,30 ether,0,amy,block.timestamp));uint b=cap(c,k,x);uint p1=at(ck(x),1e24);assertEq(px(o.keyOf(c)),pr,"nobody traded the coin");
    emit log_named_uint("the other coin rose, %",p1*100/p0-100);emit log_named_uint("our coin's market cap rose, %",b*100/a-100);assertGt(b,a*11/10);}
  function test_one_buy_with_hype_buys_everything_inside() public {(address c,address k,address x)=go();uint p0=at(ck(x),1e24);uint a=cap(c,k,x);uint sh=2 ether*1e18/value2(k,x)*90/100;uint h=bob.balance;PoolKey[][] memory r=rts(k,x);vm.prank(bob);uint g=o.buy{value:2 ether}(c,sh,r,1,bob,block.timestamp);assertEq(T(c).balanceOf(bob),g);none(c,k,x);assertLt(h-bob.balance,2 ether);
    assertGt(at(ck(x),1e24),p0,"the other coin was bought too");assertGt(cap(c,k,x),a);emit log_named_decimal_uint("spent",h-bob.balance,18);
    vm.startPrank(bob);uint h1=bob.balance;uint out=o.sell(c,g,r,0,1,bob,block.timestamp);vm.stopPrank();assertEq(bob.balance-h1,out);none(c,k,x);emit log_named_decimal_uint("back after selling all",out,18);assertGt(out,(h-h1)*80/100);assertLt(out,h-h1);}
  function value2(address k,address x) internal view returns(uint256 v){address[] memory a=CC(k).assets();uint256[] memory g=CC(k).previewRedeem(1e18);for(uint i;i<a.length;i++)v+=at(a[i]==x?ck(x):hp(a[i])[0],g[i]);}
  function test_one_fees() public {(address c,address k,address x)=go();PoolKey[][] memory r=rts(k,x);uint sh=1 ether*1e18/value2(k,x)*90/100;vm.prank(bob);uint g=o.buy{value:1 ether}(c,sh,r,1,bob,block.timestamp);vm.startPrank(bob);o.sell(c,g/2,r,0,1,bob,block.timestamp);vm.stopPrank();uint s0=T(c).totalSupply();(uint s,uint b)=o.collect(c);assertGt(s,0);assertGt(b,0);assertEq(s0-T(c).totalSupply(),b);assertEq(o.owed(plat,k),s*4000/30000);assertEq(o.owed(ash,k),s-s*4000/30000);
    address[] memory l=new address[](1);l[0]=c;vm.prank(ash);o.claimMany(l,ash);vm.prank(plat);o.claim(k,plat);assertEq(T(k).balanceOf(address(o)),0);assertGt(T(k).balanceOf(ash),0);vm.prank(kid);assertEq(o.claim(k,kid),0);}
  function test_one_with_a_basket_that_exists() public {(address k,PoolKey[][] memory r)=lonely();One.Launch memory l=lnch("EXI",0);l.pair=k;l.routes=r;l.shares=1 ether*1e18/value(k,1e18)*95/100;PosyLauncher.Basket memory b;vm.prank(ash);(address c,address p,)=o.launch{value:1 ether}(l,b);assertEq(p,k);assertGt(T(c).balanceOf(ash),0);assertEq(address(o).balance,0);}
  function test_one_refuses() public {address x=other();PosyLauncher.Basket memory b=legsOf(x);One.Launch memory l=lnch("BAD",0);l.minCoins=1e27;vm.startPrank(ash);vm.expectRevert();o.launch{value:1.2 ether}(l,b);l.minCoins=0;l.fee=200000;vm.expectRevert(One.BadLaunch.selector);o.launch{value:1.2 ether}(l,b);l.fee=30000;l.pair=NV;vm.expectRevert(One.BadLaunch.selector);o.launch{value:1.2 ether}(l,b);vm.stopPrank();vm.expectRevert(One.NoMarket.selector);o.collect(NV);vm.expectRevert(Base.Unauthorized.selector);o.unlockCallback("");}
  function test_one_many_salts_both_orders() public {bool a;bool b;address x=other();for(uint i;i<6;i++){uint s=vm.snapshotState();vm.prank(ash);(address c,address k,)=o.launch{value:1.2 ether}(lnch("ORD",bytes32(i+10)),legsOf(x));c<k?a=true:b=true;assertApproxEqRel(cap(c,k,x),500*value2(k,x),0.2e18);assertGt(T(c).balanceOf(ash),0);vm.revertToState(s);}assertTrue(a&&b,"both orders seen");}
  /// raw Uniswap, for people who go round us
  function unlockCallback(bytes calldata d) external virtual returns(bytes memory){(PoolKey memory k,int256 l,,,,int24 lo,int24 hi)=abi.decode(d,(PoolKey,int256,int256,bool,uint160,int24,int24));(int256 x,)=PM.modifyLiquidity(k,ModifyParams(lo,hi,l,0),"");
    int256 a=x>>128;int256 b=int128(x);if(a<0)_p(k.currency0,uint256(-a));if(b<0)_p(k.currency1,uint256(-b));if(a>0)PM.take(k.currency0,address(this),uint256(a));if(b>0)PM.take(k.currency1,address(this),uint256(b));return "";}
  function _p(address c,uint256 v) internal {if(c==address(0)){PM.settle{value:v}();return;}PM.sync(c);T(c).transfer(address(PM),v);PM.settle();}
  function _block(address b) internal {PoolKey memory k=lk.keyOf(b);PM.initialize(k,1<<96);PM.unlock(abi.encode(k,int256(uint256(type(uint128).max/8874)),int256(0),false,uint160(0),int24(887000),int24(887200)));}
  function _next(uint n) internal returns(address[] memory r){r=new address[](n);uint s=vm.snapshotState();vm.startPrank(kid);IWrapped(W).deposit{value:1 ether}();T(W).approve(address(CF),1 ether);address[] memory a=new address[](1);a[0]=W;uint256[] memory u=new uint256[](1);u[0]=1e6;for(uint i;i<n;i++)r[i]=CF2(address(CF)).create("X","X",a,u,0);vm.stopPrank();vm.revertToState(s);}
  function test_one_edge_dust_cannot_block_the_next_basket() public {address[] memory r=_next(1);_block(r[0]);PosyLauncher.Coin memory c;vm.prank(ash);(,address k)=tw.launch{value:2 ether}(c,basket("NXT",5e18,0.2 ether));assertEq(k,r[0],"no number had to be skipped");}
  /// Using up the very tick our range ends at takes more HYPE than anybody will spend on it.
  function test_one_edge_filling_our_own_edge_is_dear() public {address[] memory r=_next(1);PoolKey memory k=lk.keyOf(r[0]);PM.initialize(k,1<<96);vm.deal(address(this),3000 ether);vm.expectRevert();this.fill(k,500000,500200);vm.expectRevert();this.fill(k,500000,887200);vm.expectRevert();this.fill(k,499800,500000);vm.deal(address(this),20000 ether);this.fill(k,500000,500200);assertLt(address(this).balance,17000 ether,"thousands of HYPE for one basket");}
  function fill(PoolKey memory k,int24 lo,int24 hi) external {PM.unlock(abi.encode(k,int256(uint256(type(uint128).max/8874)),int256(0),false,uint160(0),lo,hi));}
  function test_one_only_a_seller_loses_coins() public {(address c,address k,address x)=go();PoolKey[][] memory r=rts(k,x);uint h=T(c).balanceOf(ash);vm.prank(bob);vm.expectRevert();T2(c).transferFrom(ash,bob,1);vm.prank(bob);vm.expectRevert();o.sell(c,1e18,r,0,0,bob,block.timestamp);assertEq(T(c).balanceOf(ash),h);assertEq(T2(c).allowance(ash,bob),0);vm.prank(ash);T(c).approve(bob,5);vm.prank(bob);T2(c).transferFrom(ash,bob,5);assertEq(T2(c).allowance(ash,bob),0);}
  function test_one_fees_in_hype_and_moved() public {(address c,address k,address x)=go();PoolKey[][] memory r=rts(k,x);uint sh=1 ether*1e18/value2(k,x)*90/100;vm.prank(bob);o.buy{value:1 ether}(c,sh,r,1,bob,block.timestamp);uint h=ash.balance;vm.prank(ash);uint v=o.claimHype(c,r,0,1,ash,block.timestamp);assertEq(ash.balance-h,v);emit log_named_decimal_uint("fees of a 1 HYPE buy and the first buy, in HYPE",v,18);assertGt(v,0.03 ether);assertEq(o.owed(ash,k),0);none(c,k,x);
    vm.prank(bob);vm.expectRevert(Base.Unauthorized.selector);o.moveOwner(c,bob);vm.prank(ash);o.moveOwner(c,kid);vm.prank(bob);o.buy{value:1 ether}(c,sh,r,1,bob,block.timestamp);o.collect(c);assertEq(o.owed(ash,k),0);assertGt(o.owed(kid,k),0);}
  function test_one_liquidity_stays() public {(address c,,)=go();PoolKey memory p=o.keyOf(c);(,,,int24 lo,uint128 L)=o.markets(c);vm.expectRevert();PM.unlock(abi.encode(p,-int256(uint256(L)),int256(0),false,uint160(0),lo,lo+200000));o.collect(c);(,,,,uint128 M)=o.markets(c);assertEq(L,M);}
  function test_one_late_or_dear_orders_do_nothing() public {(address c,address k,address x)=go();PoolKey[][] memory r=rts(k,x);uint sh=1 ether*1e18/value2(k,x)*90/100;uint h=bob.balance;vm.startPrank(bob);vm.expectRevert(One.Expired.selector);o.buy{value:1 ether}(c,sh,r,1,bob,block.timestamp-1);vm.expectPartialRevert(One.TooLittle.selector);o.buy{value:1 ether}(c,sh,r,1e30,bob,block.timestamp);vm.expectRevert();o.buy{value:0.1 ether}(c,sh,r,1,bob,block.timestamp);assertEq(bob.balance,h);uint g=o.buy{value:1 ether}(c,sh,r,1,bob,block.timestamp);vm.expectPartialRevert(One.TooLittle.selector);o.sell(c,g,r,0,100 ether,bob,block.timestamp);assertEq(T(c).balanceOf(bob),g);vm.stopPrank();}
  // --- what the attack of 26 December found
  function test_one_fix_no_market_inside_and_no_rules() public {(address k,PoolKey[][] memory r)=lonely();PosyLauncher.Basket memory b=legsOf(other());b.legs[2]=made(k,r,1e18,value(k,1e18)*12/10);vm.prank(ash);vm.expectRevert(One.BadLaunch.selector);o.launch{value:3 ether}(lnch("NES",0),b);b=legsOf(other2());b.rule=PosyLauncher.Rule(true,0.001 ether,0,0,0);vm.prank(ash);vm.expectRevert(One.BadLaunch.selector);o.launch{value:3 ether}(lnch("RUL",0),b);}
  function other2() internal returns(address c){PosyLauncher.Basket memory b;PosyLauncher.Coin memory cc=coin("HERM2",1 ether,0,10000,0,0);cc.params.salt=bytes32(uint256(2));vm.prank(kid);(c,)=tw.launch{value:3 ether}(cc,b);vm.warp(block.timestamp+5);}
  function test_one_fix_a_frozen_token_does_not_lock_anybody_in() public {(address c,address k,address x)=go();PoolKey[][] memory r=rts(k,x);uint sh=1 ether*1e18/value2(k,x)*90/100;vm.startPrank(bob);uint g=o.buy{value:1 ether}(c,sh,r,1,bob,block.timestamp);
    vm.mockCallRevert(x,abi.encodeWithSelector(0xa9059cbb),"frozen");vm.expectRevert();o.sell(c,g/2,r,0,1,bob,block.timestamp);uint i;address[] memory a=CC(k).assets();for(uint j;j<a.length;j++)if(a[j]==x)i=j;r[i]=new PoolKey[](0);
    uint h=bob.balance;uint out=o.sell(c,g/2,r,1<<i,1,bob,block.timestamp);assertEq(bob.balance-h,out);assertGt(out,0.2 ether);uint s0=o.sellForShares(c,g/4,1,bob,block.timestamp);assertEq(T(k).balanceOf(bob),s0);vm.expectPartialRevert(One.TooLittle.selector);o.sellForShares(c,g/8,1e30,bob,block.timestamp);vm.stopPrank();vm.clearMockedCalls();none(c,k,x);assertEq(T(k).balanceOf(address(o)),0);}
  function test_one_fix_nothing_goes_to_nobody() public {(address c,address k,address x)=go();PoolKey[][] memory r=rts(k,x);vm.startPrank(ash);vm.expectRevert(Base.Unauthorized.selector);o.sell(c,1e18,r,0,0,address(0),block.timestamp);vm.expectRevert(Base.Unauthorized.selector);o.claimHype(c,r,0,0,address(0),block.timestamp);vm.expectRevert(Base.Unauthorized.selector);o.buy{value:1 ether}(c,1e18,r,0,address(0),block.timestamp);vm.expectRevert(Base.Unauthorized.selector);o.sellForShares(c,1e18,0,address(0),block.timestamp);vm.stopPrank();}
  function test_one_fix_pool_opened_first_then_a_new_salt() public {address x=other();uint s=vm.snapshotState();vm.prank(ash);(address c,address k,)=o.launch{value:1.2 ether}(lnch("FST",0),legsOf(x));vm.revertToState(s);(address a,address b)=c<k?(c,k):(k,c);PM.initialize(PoolKey(a,b,30000,200,address(0)),1<<96);vm.prank(ash);vm.expectRevert(One.CoinPoolTaken.selector);o.launch{value:1.2 ether}(lnch("FST",0),legsOf(x));vm.prank(ash);(c,,)=o.launch{value:1.2 ether}(lnch("FST",bytes32(uint256(9))),legsOf(x));assertGt(T(c).balanceOf(ash),0);}
  function test_one_fix_a_token_that_does_not_answer() public {(address c,address k,address x)=go();PoolKey[][] memory r=rts(k,x);uint sh=1 ether*1e18/value2(k,x)*90/100;vm.startPrank(bob);uint g=o.buy{value:1 ether}(c,sh,r,1,bob,block.timestamp);uint i;address[] memory a=CC(k).assets();for(uint j;j<a.length;j++)if(a[j]==x)i=j;r[i]=new PoolKey[](0);vm.mockCallRevert(x,abi.encodeWithSelector(0x70a08231,address(o)),"dead");assertGt(o.sell(c,g/2,r,1<<i,1,bob,block.timestamp),0.2 ether);vm.stopPrank();}
  function test_one_fix_no_existing_pair_with_rules() public {PosyLauncher.Coin memory c;PosyLauncher.Basket memory b=basket("RLD",5e18,0);b.rule=PosyLauncher.Rule(true,0,0,8e18,0);vm.prank(kid);(,address k)=tw.launch{value:1 ether}(c,b);One.Launch memory l=lnch("EXR",0);l.pair=k;l.shares=1e18;l.routes=new PoolKey[][](CC(k).assets().length);PosyLauncher.Basket memory z;vm.prank(ash);vm.expectRevert(One.BadLaunch.selector);o.launch{value:1 ether}(l,z);}
  // --- the basket's own pool, and the platform's part
  function pooled(address x,uint256 ph) internal view returns(PosyLauncher.Basket memory b){b=legsOf(x);b.poolHype=ph;}
  function test_one_pool_for_the_basket() public {address x=other();vm.prank(ash);(address c,address k,)=o.launch{value:1.6 ether}(lnch("HUM",bytes32(uint256(1))),pooled(x,0.4 ether));none(c,k,x);(address cr,,,uint128 nr,)=lk.locks(k);assertEq(cr,ash,"the pool's fees are the creator's");assertGt(nr,0);assertGt(T(c).balanceOf(ash),0);
    // the pool shows what a share is worth
    assertApproxEqRel(at(lk.keyOf(k),1e18),value2(k,x),0.05e18);vm.startPrank(bob);uint g=RT.swapExactIn{value:0.02 ether}(SwapIn(lk.keyOf(k),true,0.02 ether,0,bob,block.timestamp));T(k).approve(address(RT),g);RT.swapExactIn(SwapIn(lk.keyOf(k),false,uint128(g),0,bob,block.timestamp));vm.stopPrank();
    address[] memory l=new address[](1);l[0]=k;uint h=ash.balance;vm.prank(ash);lk.claimMany(l,ash);assertGt(ash.balance,h);assertEq(lk.owed(address(o),k),0);assertEq(lk.owed(address(o),address(0)),0);
    PoolKey[][] memory r=rts(k,x);uint sh=1 ether*1e18/value2(k,x)*90/100;vm.prank(bob);uint q=o.buy{value:1 ether}(c,sh,r,1,bob,block.timestamp);vm.prank(bob);assertGt(o.sell(c,q,r,0,1,bob,block.timestamp),0.7 ether);none(c,k,x);}
  function test_one_pool_of_any_size() public {address x=other();uint96[4] memory v=[uint96(0.001 ether),0.05 ether,1 ether,20 ether];for(uint i;i<4;i++){uint s=vm.snapshotState();PosyLauncher.Basket memory b=pooled(x,v[i]);for(uint j;j<3;j++)b.legs[j].hype=0.4 ether+uint(v[i])/2;vm.deal(ash,200 ether);uint h=ash.balance;uint sum=1.2 ether+uint(v[i])*5/2;vm.prank(ash);(address c,address k,)=o.launch{value:sum}(lnch("SZ",bytes32(i)),b);none(c,k,x);assertEq(address(lk).balance,0);assertLe(h-ash.balance,sum);(address cr,,,,)=lk.locks(k);assertEq(cr,ash);vm.revertToState(s);}}
  function test_one_pool_opened_first_by_a_stranger() public {address x=other();uint s=vm.snapshotState();vm.prank(ash);(,address k,)=o.launch{value:1.6 ether}(lnch("ST",0),pooled(x,0.4 ether));vm.revertToState(s);PM.initialize(lk.keyOf(k),1<<96);vm.prank(ash);(,address k2,)=o.launch{value:1.6 ether}(lnch("ST",0),pooled(x,0.4 ether));assertEq(k,k2);assertApproxEqRel(at(lk.keyOf(k),1e18),value2(k,x),0.05e18);}
  function test_one_platform_is_four_tenths_of_a_percent() public {address x=other();uint24[3] memory f=[uint24(10000),30000,100000];for(uint i;i<3;i++){uint s=vm.snapshotState();One.Launch memory l=lnch("FEE",bytes32(i));l.fee=f[i];vm.prank(ash);(address c,address k,)=o.launch{value:1.2 ether}(l,legsOf(x));o.collect(c);uint p0=o.owed(plat,k);PoolKey[][] memory r=rts(k,x);uint sh=1 ether*1e18/value2(k,x)*80/100;vm.prank(bob);o.buy{value:1 ether}(c,sh,r,1,bob,block.timestamp);o.collect(c);assertApproxEqRel(o.owed(plat,k)-p0,sh*4/1000,0.0001e18);vm.revertToState(s);}}
  function test_one_platform_can_be_handed_on() public {(address c,address k,)=go();vm.prank(ash);vm.expectRevert(Base.Unauthorized.selector);o.movePlatform(ash);vm.prank(kid);vm.expectRevert(Base.Unauthorized.selector);o.acceptPlatform();vm.startPrank(plat);o.collect(c);uint a=o.owed(plat,k);assertGt(a,0);o.movePlatform(kid);vm.stopPrank();assertEq(o.platform(),plat,"not yet");vm.prank(bob);vm.expectRevert(Base.Unauthorized.selector);o.acceptPlatform();vm.prank(kid);o.acceptPlatform();assertEq(o.platform(),kid);assertEq(o.owed(plat,k),a,"what was earned stays earned");vm.prank(plat);assertEq(o.claim(k,plat),a);vm.prank(plat);vm.expectRevert(Base.Unauthorized.selector);o.movePlatform(plat);}
  /// Two creators reuse a Montra composite that has no HYPE pool of its own.
  function test_one_shared_composite_independent_markets() public {
    (address basket, PoolKey[][] memory routes) = lonely();
    assertTrue(CF.isComposite(basket));

    One.Launch memory launch = lnch("A", 0);
    launch.pair = basket;
    launch.routes = routes;
    launch.shares = 1 ether * 1e18 / value(basket, 1e18) * 90 / 100;
    PosyLauncher.Basket memory empty;
    vm.prank(ash);
    (address a, address quoteA,) = o.launch{value: 1 ether}(launch, empty);

    launch.name = "B";
    launch.symbol = "B";
    vm.prank(amy);
    (address b, address quoteB,) = o.launch{value: 1 ether}(launch, empty);
    assertEq(quoteA, basket);
    assertEq(quoteB, basket);
    assertTrue(a != b);

    uint256 priceA = px(o.keyOf(a));
    uint256 priceB = px(o.keyOf(b));
    uint256 supply = T(basket).totalSupply();
    vm.prank(bob);
    uint256 bought = o.buy{value: 1 ether}(a, launch.shares, routes, 1, bob, block.timestamp);

    assertGt(bought, 0);
    assertEq(T(a).balanceOf(bob), bought);
    assertGt(T(basket).totalSupply(), supply, "new composite shares minted");
    assertTrue(px(o.keyOf(a)) != priceA, "A moved against the composite");
    assertEq(px(o.keyOf(b)), priceB, "B kept its price in shares");
  }
}
library FullMathT { function m(uint256 a,uint256 b,uint256 d) internal pure returns(uint256){return FullMath.mulDiv(a,b,d);} }
