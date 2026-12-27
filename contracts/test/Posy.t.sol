// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "forge-std/Test.sol";
import "./Types.sol";
struct SwapIn{PoolKey key;bool zeroForOne;uint128 amountIn;uint128 minAmountOut;address recipient;uint256 deadline;}
interface IRouter { function swapExactIn(SwapIn calldata) external payable returns(uint256); }
interface T { function balanceOf(address) external view returns(uint256); function approve(address,uint256) external returns(bool); function totalSupply() external view returns(uint256); function transfer(address,uint256) external returns(bool); function distribute() external returns(uint256); function earned(address) external view returns(uint256);}
interface CC { function harvest(uint256) external; function claimMask() external view returns(uint256); function assets() external view returns(address[] memory); function previewRedeem(uint256) external view returns(uint256[] memory); function redeem(uint256,address,uint256,uint256[] calldata) external returns(uint256[] memory);}
struct ZBuy{address composite;uint256 shares;PoolKey[][] routes;uint256[] maxSpend;address to;uint256 deadline;}
interface Z { function zapIn(ZBuy calldata) external payable returns(uint256[] memory); }
abstract contract Kit is Test {
  function pot(address c) internal view returns(uint256 p){(,,,p,,,,,)=bn.jobs(c);}
  IPM constant PM=IPM(0xE2e105d3F7209A9DA11f83cCf3E7398a753823F1); address constant LF=0x38D3ef3A06D18fA3286Fb5dEAfe611be725fcD15; ICompositeFactory constant CF=ICompositeFactory(0x8263E6DA770ee872c48A57E934Fc633f519205ab);
  address constant W=0xbA876237B0F021A6c6D852d6c26E107997cC5E81; address constant NV=0x11265018bF2d5a99fb71EFaE73aD670203C1dF44; address constant SP=0x437c847644ff22Cbcf0eA56896aA25504Aad93b4; address constant HK=0x6b1216A40B65c83e9c9e18a562C446697B8cf8EC;
  IRouter constant RT=IRouter(0xc6E9a8E1a99023B67067B8A3605403b8d7B3A157); Z constant ZAP=Z(0x8D92c4691A737840C7555Fc00FbbB84df5190490);
  PosyLauncher tw; Feeder fd; BasketLocker lk; Works bn; address plat=makeAddr("platform"); address ash=makeAddr("ash"); address bob=makeAddr("bob"); address amy=makeAddr("amy"); address kid=makeAddr("kid");
  receive() external payable {}
  function setUp() public virtual {
    vm.createSelectFork(vm.envOr("FORK_URL",string("https://rpc.montramarkets.xyz")),31066855); vm.etch(address(0x64),hex"4360005260206000f3");
    tw=PosyLauncher(payable(vm.deployCode("out/PosyLauncher.sol/PosyLauncher.json",abi.encode(PM,LF,CF,W,plat,uint16(1000))))); lk=tw.locker(); bn=tw.works(); fd=Feeder(payable(vm.deployCode("out/Feeder.sol/Feeder.json",abi.encode(tw.book(),plat,uint256(1000)))));
    vm.deal(ash,100 ether);vm.deal(bob,1000 ether);vm.deal(amy,1000 ether);vm.deal(kid,100 ether);
  }
  function hp(address t) internal pure returns(PoolKey[] memory p){p=new PoolKey[](1);p[0]=PoolKey(address(0),t,3000,60,address(0));}
  function coin(string memory s,uint256 first,uint16 toB,uint16 cr,uint16 ho,uint16 bu) internal pure returns(PosyLauncher.Coin memory c){
    if(bytes(s).length>0){c.params.name=s;c.params.symbol=s;c.choice.tier=2;c.choice.openTick=166400;c.choice.slackTicks=200;}
    c.firstBuyHype=first;c.toBasketBps=toB;c.split=[cr,ho,bu,0];}
  function basket(string memory s,uint256 shares,uint256 ph) internal pure returns(PosyLauncher.Basket memory b){
    b.name=s;b.symbol=s;b.shares=shares;b.poolHype=ph;b.legs=new PosyLauncher.Leg[](3);
    b.legs[0]=PosyLauncher.Leg(NV,hp(NV),0.2 ether,1,false,new PoolKey[][](0));b.legs[1]=PosyLauncher.Leg(SP,hp(SP),0.2 ether,1,false,new PoolKey[][](0));b.legs[2]=PosyLauncher.Leg(W,new PoolKey[](0),0.2 ether,1,false,new PoolKey[][](0));}
  function _launch() internal returns(address c,address b){vm.prank(ash);(c,b)=tw.launch{value:3 ether}(coin("TWN",0.5 ether,4000,5000,3000,2000),basket("TWNB",10e18,0.3 ether));}
  function empty(address c,address b) internal view {assertEq(address(tw).balance,0);if(c!=address(0))assertEq(T(c).balanceOf(address(tw)),0);if(b!=address(0)){assertEq(T(b).balanceOf(address(tw)),0);address[] memory a=CC(b).assets();for(uint i;i<a.length;i++)assertEq(T(a[i]).balanceOf(address(tw)),0);}}
  function ck(address c) internal pure returns(PoolKey memory){return PoolKey(address(0),c,0x800000,200,HK);}
  function churn(address c,uint256 v) internal {vm.startPrank(bob);uint g=RT.swapExactIn{value:v}(SwapIn(ck(c),true,uint128(v),0,bob,block.timestamp));T(c).approve(address(RT),g);RT.swapExactIn(SwapIn(ck(c),false,uint128(g),0,bob,block.timestamp));vm.stopPrank();}
  function wi(address b,address t) internal view returns(uint256){address[] memory a=CC(b).assets();for(uint i;i<a.length;i++)if(a[i]==t)return i;revert("no leg");}
}
contract PosyTest is Kit {
  function test_launch_all_in_one() public {uint h=ash.balance;(address c,address b)=_launch();emit log_named_decimal_uint("launch cost HYPE",h-ash.balance,18);empty(c,b);assertGt(T(b).balanceOf(ash),0);assertGt(T(c).balanceOf(ash),0);assertGt(CC(b).claimMask(),0);assertEq(CC(b).assets().length,4);
    (address cr,,,uint128 L,)=lk.locks(b);assertEq(cr,ash);assertGt(L,0);emit log_named_decimal_uint("shares to creator",T(b).balanceOf(ash),18);}
  function test_coin_trades_feed_basket_creator_burn_platform() public {(address c,address b)=_launch();churn(c,20 ether);
    ISplitter s=ISplitter(ILaunchHook(HK).recipientOf(ILaunchToken(c).poolId()));s.distribute();
    emit log_named_decimal_uint("creator owed",s.owed(ash),18);emit log_named_decimal_uint("platform owed",s.owed(plat),18);emit log_named_decimal_uint("burn owed",s.owed(address(bn)),18);
    uint tot=s.owed(ash)+s.owed(plat)+s.owed(address(bn));assertGt(tot,0);assertApproxEqRel(s.owed(plat)*9,s.owed(ash)*2,0.01e18);
    uint i=wi(b,W);uint a=CC(b).previewRedeem(1e18)[i];T(c).distribute();skip(3601);CC(b).harvest(CC(b).claimMask());uint z=CC(b).previewRedeem(1e18)[i];emit log_named_decimal_uint("WHYPE per share before",a,18);emit log_named_decimal_uint("after",z,18);assertGt(z,a);
    skip(61);uint sup=T(c).totalSupply();vm.prank(kid);(uint used,uint out)=bn.run(c);assertEq(sup-T(c).totalSupply(),out);assertGt(out,0);emit log_named_decimal_uint("burn run spent",used,18);
    vm.expectRevert(abi.encodeWithSelector(Works.TooSoon.selector,block.timestamp+60));bn.run(c);
    uint q=ash.balance;uint o=s.owed(ash);vm.prank(ash);s.collect(ash,o);assertEq(ash.balance-q,o);}
  function test_anyone_trades_basket_pool_creator_earns() public {(,address b)=_launch();PoolKey memory k=lk.keyOf(b);
    vm.startPrank(amy);uint g=RT.swapExactIn{value:0.05 ether}(SwapIn(k,true,0.05 ether,0,amy,block.timestamp));T(b).approve(address(RT),g);RT.swapExactIn(SwapIn(k,false,uint128(g/2),0,amy,block.timestamp));vm.stopPrank();
    (uint h,uint sh)=lk.collect(b);assertGt(h,0);assertGt(sh,0);assertApproxEqRel(h,0.0005 ether,0.02e18);assertEq(lk.owed(plat,address(0)),h/10);
    uint q=ash.balance;vm.startPrank(ash);lk.claim(address(0),ash);lk.claim(b,ash);vm.stopPrank();assertGt(ash.balance,q);emit log_named_decimal_uint("pool fees HYPE",h,18);}
  function test_montra_zap_mints_and_pays_coin_fee() public {(address c,address b)=_launch();address[] memory A=CC(b).assets();PoolKey[][] memory r=new PoolKey[][](A.length);uint256[] memory m=new uint256[](A.length);
    for(uint i;i<A.length;i++){m[i]=2 ether;if(A[i]==W)continue;r[i]=new PoolKey[](1);r[i][0]=A[i]==c?ck(c):hp(A[i])[0];}
    ISplitter s=ISplitter(ILaunchHook(HK).recipientOf(ILaunchToken(c).poolId()));s.distribute();uint a=s.owed(ash);
    vm.prank(amy);ZAP.zapIn{value:8 ether}(ZBuy(b,5e18,r,m,amy,block.timestamp));assertEq(T(b).balanceOf(amy),5e18);s.distribute();assertGt(s.owed(ash),a);emit log_named_decimal_uint("creator earned from one basket mint",s.owed(ash)-a,18);
    vm.prank(amy);CC(b).redeem(5e18,amy,0,new uint256[](A.length));assertGt(T(NV).balanceOf(amy),0);}
  function test_basket_only() public {PosyLauncher.Coin memory c;vm.prank(ash);(address t,address b)=tw.launch{value:2 ether}(c,basket("ONLY",5e18,0.2 ether));assertEq(t,address(0));empty(t,b);assertEq(CC(b).assets().length,3);}
  function test_coin_only() public {PosyLauncher.Basket memory b;vm.prank(ash);(address t,address k)=tw.launch{value:1 ether}(coin("SOLO",0.1 ether,0,10000,0,0),b);assertEq(k,address(0));empty(t,k);assertGt(T(t).balanceOf(ash),0);}
  function test_basket_of_baskets() public {(,address b)=_launch();PosyLauncher.Basket memory p=basket("TOP",4e18,0.1 ether);p.legs[1]=p.legs[2];PoolKey[] memory k=new PoolKey[](1);k[0]=lk.keyOf(b);p.legs[2]=PosyLauncher.Leg(b,k,0.05 ether,1,false,new PoolKey[][](0));lk.collect(b);uint o=lk.owed(ash,address(0));
    vm.prank(kid);(,address top)=tw.launch{value:2 ether}(coin("KID",0.2 ether,5000,10000,0,0),p);empty(address(0),top);assertGt(T(b).balanceOf(top),0);lk.collect(b);assertGt(lk.owed(ash,address(0)),o);emit log_named_decimal_uint("inner creator earned from outer launch",lk.owed(ash,address(0))-o,18);}
  function test_pool_opened_early_at_fake_price() public {
    // the attacker works out the next basket's address by running the same launch first
    uint snap=vm.snapshotState();(,address b)=_launch();(,,,uint128 L,)=lk.locks(b);vm.revertToState(snap);
    vm.prank(kid);PM.initialize(lk.keyOf(b),4295128740*1000);(,address b2)=_launch();assertEq(b2,b);(,,,uint128 L2,)=lk.locks(b);assertApproxEqRel(L2,L,0.001e18);}
  function test_refund_never_touches_others_fees() public {(,address b)=_launch();vm.prank(amy);RT.swapExactIn{value:0.1 ether}(SwapIn(lk.keyOf(b),true,0.1 ether,0,amy,block.timestamp));lk.collect(b);uint o=address(lk).balance;assertGt(o,0);
    PosyLauncher.Coin memory c;PosyLauncher.Basket memory k=basket("K",5e18,0.5 ether);vm.prank(kid);tw.launch{value:2 ether}(c,k);assertEq(address(lk).balance,o);}
  function test_nobody_takes_the_liquidity() public {(,address b)=_launch();vm.expectRevert(Base.Unauthorized.selector);lk.unlockCallback(abi.encode(uint8(1),b,uint160(0),uint256(0)));vm.prank(kid);vm.expectRevert(Base.Unauthorized.selector);lk.moveCreator(b,kid);vm.expectRevert(Base.Unauthorized.selector);lk.open{value:1}(b,kid,0,1,kid);}
  function test_sandwiching_the_burn_loses() public {(address c,)=_launch();churn(c,60 ether);uint h=bob.balance;vm.startPrank(bob);uint g=RT.swapExactIn{value:5 ether}(SwapIn(ck(c),true,5 ether,0,bob,block.timestamp));skip(61);bn.run(c);T(c).approve(address(RT),g);RT.swapExactIn(SwapIn(ck(c),false,uint128(g),0,bob,block.timestamp));vm.stopPrank();assertLt(bob.balance,h);emit log_named_decimal_uint("sandwicher lost",h-bob.balance,18);}
  function test_bad_split_refused() public {PosyLauncher.Basket memory b;vm.expectRevert(PosyLauncher.BadSplit.selector);vm.prank(ash);tw.launch{value:1 ether}(coin("X",0.1 ether,0,5000,0,0),b);}
}
