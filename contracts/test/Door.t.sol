// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
// The door: the coin's one market, reached through a HYPE pool that Montra's Swap page and any Uniswap v4 router can trade.
import "./One.t.sol";
struct Hop { address intermediateCurrency; uint24 fee; int24 tickSpacing; address hooks; bytes hookData; }
struct ExIn { address exactCurrency; Hop[] path; uint128 exactAmount; }
interface IQ { function quoteExactInput(ExIn calldata) external returns(uint256,uint256); function quoteExactOutput(ExIn calldata) external returns(uint256,uint256); }
interface IUR { function execute(bytes calldata,bytes[] calldata,uint256) external payable; }
interface IP2 { function approve(address,address,uint160,uint48) external; }
struct PH { address currency; uint24 fee; int24 tickSpacing; address hooks; }
struct PC { address manager; address router; address permit2; address token; address hype; PH[] buy; PH[] sell; uint128 amountIn; }
struct PQ { bool ok; uint256 amountIn; uint256 amountOut; bytes why; }
struct PR { uint8 verdict; uint8 reached; bytes why; PQ buyQuote; uint256 bought; uint256 sent; uint256 returned; PQ sellQuote; uint256 hypeBack; uint256 buyGas; uint256 sellGas; }
interface Probe { function check(PC calldata) external returns(PR memory); }
struct UIn { address currencyIn; Hop[] path; uint256[] minHopPriceX36; uint128 amountIn; uint128 amountOutMinimum; }
contract DoorTest is OneTest {
  Door d; IQ constant Q=IQ(0x379F556c5a748BD7Cc9baF0F7A344094Ac1814f5); IUR constant UR=IUR(0xA13f7611115752DEB2B13813BDDE16A5073e4b45); IP2 constant P2=IP2(0x000000000022D473030F116dDEE9F6B43aC78BA3);
  function setUp() public virtual override {super.setUp();d=o.door();}
  /// a coin against real tokens of the chain, by their numbers in Legs
  function against(uint8[] memory n,uint256 each) internal returns(address c,address k,PoolKey[][] memory r){
    PosyLauncher.Basket memory b;b.name="MIX";b.symbol="MIX";b.shares=10e18;b.legs=new PosyLauncher.Leg[](n.length);uint256 sum;bool w=n[0]==0;
    for(uint i;i<n.length;i++){(address t,PoolKey[] memory p,bool cl,address rw)=Legs.at(n[i]);b.legs[i]=PosyLauncher.Leg(t,p,each,1,cl&&rw==address(0)&&w,new PoolKey[][](0));sum+=each;}
    One.Launch memory l=lnch("HUM",bytes32(uint256(7)));l.opening=60 ether*10e18/sum;l.routes=order(b.legs);r=l.routes;uint g=gasleft();vm.prank(ash);(c,k,)=o.launch{value:sum+1e10}(l,b);emit log_named_uint("launch gas",g-gasleft());}
  function order(PosyLauncher.Leg[] memory l) internal pure returns(PoolKey[][] memory r){uint n=l.length;address[] memory a=new address[](n);r=new PoolKey[][](n);for(uint i;i<n;i++){uint j=i;for(;j>0&&l[i].token<a[j-1];j--){a[j]=a[j-1];r[j]=r[j-1];}a[j]=l[i].token;r[j]=l[i].path;}}
  function six() internal pure returns(uint8[] memory n){n=new uint8[](6);(n[0],n[1],n[2],n[3],n[4],n[5])=(4,11,12,14,16,17);} // MONTRA BLOB LEASH CHAMELEON PURR UNSEEN
  function seven() internal pure returns(uint8[] memory n){n=new uint8[](7);(n[0],n[1],n[2],n[3],n[4],n[5],n[6])=(0,4,11,12,14,16,17);} // with wrapped HYPE, so the rewards of four of them are collected
  function hop(address to,PoolKey memory k) internal pure returns(Hop memory){return Hop(to,k.fee,k.tickSpacing,k.hooks,"");}
  function path(PoolKey[] memory toHype,address from,address coin,bool both) internal view returns(Hop[] memory h){uint n=toHype.length;h=new Hop[](n+(both?1:0));address cur=from;for(uint i;i<n;i++){PoolKey memory k=toHype[n-1-i];cur=k.currency0==cur?k.currency1:k.currency0;h[i]=hop(cur,k);}if(both)h[n]=hop(coin,d.keyOf(coin));}
  function qt(address from,Hop[] memory h,uint256 v) internal returns(uint256 x){(x,)=Q.quoteExactInput(ExIn(from,h,uint128(v)));}
  function uni(address who,address from,address to,Hop[] memory h,uint256 v,uint256 min) internal returns(uint256 got){
    bytes[] memory p=new bytes[](3);p[0]=abi.encode(UIn(from,h,new uint256[](0),uint128(v),uint128(min)));p[1]=abi.encode(from,v);p[2]=abi.encode(to,min);bytes[] memory i=new bytes[](1);i[0]=abi.encode(hex"070c0f",p);
    got=bal(to,who);vm.startPrank(who);if(from!=address(0)){T(from).approve(address(P2),type(uint256).max);P2.approve(from,address(UR),type(uint160).max,type(uint48).max);}UR.execute{value:from==address(0)?v:0}(hex"10",i,block.timestamp);vm.stopPrank();got=bal(to,who)-got;}
  function bal(address t,address w) internal view returns(uint256){return t==address(0)?w.balance:T(t).balanceOf(w);}
  function buyPath(address c) internal view returns(Hop[] memory){return path(new PoolKey[](0),address(0),c,true);}
  function sellPath(address c) internal view returns(Hop[] memory h){h=new Hop[](1);h[0]=hop(address(0),d.keyOf(c));}
  /// the door keeps nothing of anybody's: only the few wei left from rounding, its own price tag, and what it says it kept
  function clean(address c,address k) internal view {(,,uint256 kept,)=d.wayOf(c);assertEq(address(d).balance,kept);assertLt(kept,0.03 ether);address[] memory a=CC(k).assets();for(uint i;i<a.length;i++)assertLt(T(a[i]).balanceOf(address(d)),1000);assertEq(T(k).balanceOf(address(d)),0);assertLe(T(c).balanceOf(address(d)),1.01e18);}

  function test_door_a_buy_and_sell_like_montras_swap() public {(address c,address k,)=against(six(),0.2 ether);clean(c,k);
    uint q=qt(address(0),buyPath(c),1 ether);uint g=gasleft();uint got=uni(bob,address(0),c,buyPath(c),1 ether,q*99/100);emit log_named_uint("buy gas",g-gasleft());assertEq(got,q,"the quote is what you get");clean(c,k);(,,uint kept,)=d.wayOf(c);emit log_named_decimal_uint("left for the next buyer, of 1 HYPE",kept,18);assertLt(kept,0.002 ether);
    uint q2=qt(c,sellPath(c),got);g=gasleft();uint back=uni(bob,c,address(0),sellPath(c),got,q2*99/100);emit log_named_uint("sell gas",g-gasleft());assertEq(back,q2);emit log_named_decimal_uint("back from 1 HYPE",back,18);assertGt(back,0.75 ether);assertLt(back,1 ether);clean(c,k);}
  /// The same money through the door and through Posy's own way in buys the same, and both move one price.
  function test_door_same_market_same_price() public {(address c,address k,PoolKey[][] memory r)=against(six(),0.2 ether);uint s=vm.snapshotState();uint x=uni(bob,address(0),c,buyPath(c),1 ether,1);uint pd=px(o.keyOf(c));vm.revertToState(s);
    uint sh=1 ether*1e18/_val(k,r)*93/100;vm.prank(bob);uint h=bob.balance;uint y=o.buy{value:1.3 ether}(c,sh,r,1,bob,block.timestamp);uint spent=h-bob.balance;emit log_named_decimal_uint("coins for a HYPE, door / Posy",x*spent/y,18);assertApproxEqRel(x*spent/1e18,y,0.02e18);assertApproxEqRel(pd,px(o.keyOf(c)),0.02e18);}
  function _val(address k,PoolKey[][] memory r) internal view returns(uint256 v){address[] memory a=CC(k).assets();uint256[] memory g=CC(k).previewRedeem(1e18);for(uint i;i<a.length;i++){uint x=g[i];address cur=a[i];for(uint j=r[i].length;j>0;j--){PoolKey memory q=r[i][j-1];uint p=px(q);bool two=q.currency1==cur;x=two?FullMathT.m(FullMathT.m(x,1<<96,p),1<<96,p):FullMathT.m(FullMathT.m(x,p,1<<96),p,1<<96);cur=two?q.currency0:q.currency1;}v+=x;}}
  function _deep(address c,address k,PoolKey[][] memory r) internal view returns(uint256){PoolKey memory p=o.keyOf(c);uint256 s=px(p);uint256 sh=p.currency0==c?FullMathT.m(FullMathT.m(1e24,s,1<<96),s,1<<96):FullMathT.m(FullMathT.m(1e24,1<<96,s),1<<96,s);return sh*_val(k,r)/1e18;}
  /// Montra's own Swap page, or rather the very code it runs before it lets anybody trade an unknown token: a buy, a transfer and a sale.
  function test_door_montras_own_check_passes() public {_montra(six(),0.1 ether);}
  function test_door_montras_own_check_three() public {uint8[] memory n=new uint8[](3);(n[0],n[1],n[2])=(4,11,2);_montra(n,0.1 ether);}
  function test_door_montras_own_check_rewards() public {_montra(seven(),0.1 ether);}
  function test_door_montras_own_check_ten() public {uint8[] memory n=new uint8[](10);for(uint8 i;i<10;i++)n[i]=[4,11,12,14,16,17,2,5,6,13][i];_montra(n,0.1 ether);}
  function _montra(uint8[] memory n,uint128 v) internal {(address c,,)=against(n,0.2 ether);address e=0x00000000000000006d6f6E7472612d70726F6265;vm.etch(e,vm.parseBytes(vm.readFile("test/montra-probe.hex")));vm.deal(e,1000 ether);PH[] memory b=new PH[](1);PH[] memory s=new PH[](1);PoolKey memory p=d.keyOf(c);b[0]=PH(c,p.fee,p.tickSpacing,p.hooks);s[0]=PH(address(0),p.fee,p.tickSpacing,p.hooks);
    vm.prank(address(0));PR memory r=Probe(e).check(PC(address(PM),address(UR),address(P2),c,address(0),b,s,v));emit log_named_uint("verdict (1 is sold)",r.verdict);emit log_named_uint("reached",r.reached);emit log_named_bytes("why",r.why);emit log_named_uint("buy gas",r.buyGas);emit log_named_uint("sell gas",r.sellGas);emit log_named_decimal_uint("back from 0.1",r.hypeBack,18);assertEq(r.verdict,1);assertEq(r.bought,r.buyQuote.amountOut);}
  /// What Montra's page needs to list a pool: a price above zero and liquidity above zero in the pool's own storage.
  function test_door_montra_sees_a_pool() public {(address c,,)=against(six(),0.2 ether);bytes32 id=keccak256(abi.encode(d.keyOf(c)));assertGt(px(d.keyOf(c)),0);assertGt(uint128(uint256(PM.extsload(bytes32(uint256(keccak256(abi.encode(id,uint256(6))))+3)))),0);}
  /// Paying with a token inside, and being paid in one: two pools or three, one swap, one price.
  function test_door_pay_with_what_is_inside() public {(address c,address k,PoolKey[][] memory r)=against(six(),0.2 ether);address[] memory a=CC(k).assets();
    for(uint i;i<a.length;i++){uint got=uni(kid,address(0),a[i],_out(r[i]),0.3 ether,1);uint p0=_deep(c,k,r);Hop[] memory h=path(r[i],a[i],c,true);uint q=qt(a[i],h,got);assertEq(uni(kid,a[i],c,h,got,q),q);assertGt(_deep(c,k,r),p0);Hop[] memory b=_from(c,r[i]);q=qt(c,b,T(c).balanceOf(kid));assertEq(uni(kid,c,a[i],b,T(c).balanceOf(kid),q),q);assertGt(q,got*70/100);assertEq(T(c).balanceOf(kid),0);clean(c,k);}}
  function _out(PoolKey[] memory p) internal pure returns(Hop[] memory h){h=new Hop[](p.length);address cur;for(uint i;i<p.length;i++){cur=p[i].currency0==cur?p[i].currency1:p[i].currency0;h[i]=hop(cur,p[i]);}}
  function _from(address c,PoolKey[] memory p) internal view returns(Hop[] memory h){Hop[] memory x=_out(p);h=new Hop[](x.length+1);h[0]=hop(address(0),d.keyOf(c));for(uint i;i<x.length;i++)h[i+1]=x[i];}
  function test_door_the_shown_price_follows() public {(address c,address k,PoolKey[][] memory r)=against(six(),0.2 ether);_shown(c,k,r);uni(bob,address(0),c,buyPath(c),20 ether,1);_shown(c,k,r);uni(bob,c,address(0),sellPath(c),T(c).balanceOf(bob)/2,1);_shown(c,k,r);
    uint i;address[] memory a=CC(k).assets();(address u,,,)=Legs.at(17);for(uint j;j<a.length;j++)if(a[j]==u)i=j;uint p0=_deep(c,k,r);uni(amy,address(0),u,_out(r[i]),200 ether,1);uint p1=_deep(c,k,r);assertGt(p1,p0);d.poke(c);_shown(c,k,r);clean(c,k);}
  function _shown(address c,address k,PoolKey[][] memory r) internal view {uint s=px(d.keyOf(c));uint v=FullMathT.m(FullMathT.m(1e24,1<<96,s),1<<96,s);assertApproxEqRel(v,_deep(c,k,r),0.0001e18);}
  function test_door_sizes() public {(address c,address k,)=against(six(),0.2 ether);uint96[7] memory v=[uint96(1e9),1e13,0.001 ether,0.1 ether,5 ether,40 ether,300 ether];for(uint i;i<7;i++){uint s=vm.snapshotState();vm.deal(bob,1000 ether);uint x=uni(bob,address(0),c,buyPath(c),v[i],1);(,,uint kept,)=d.wayOf(c);emit log_named_decimal_uint("HYPE",v[i],18);emit log_named_uint("  left over, millionths",kept*1e6/(v[i]+1e10));assertLe(kept,v[i]/100+1e10);assertGt(x,0);clean2(c,k);uni(bob,c,address(0),sellPath(c),x,1);vm.revertToState(s);}}
  function clean2(address c,address k) internal view {(,,uint256 kept,)=d.wayOf(c);assertEq(address(d).balance,kept);assertEq(T(k).balanceOf(address(d)),0);}
  function test_door_exact_coins() public {(address c,address k,)=against(six(),0.2 ether);Hop[] memory h=new Hop[](1);h[0]=hop(address(0),d.keyOf(c));uint want=1e24;(uint cost,)=Q.quoteExactOutput(ExIn(c,h,uint128(want)));Lp x=new Lp(PM);vm.deal(address(x),50 ether);PM.extsload(0);x.swap(d.keyOf(c),true,int256(want));assertEq(T(c).balanceOf(address(x)),want);assertEq(50 ether-address(x).balance,cost);clean(c,k);x.swap(d.keyOf(c),false,-int256(want));assertEq(T(c).balanceOf(address(x)),0);PoolKey memory p=d.keyOf(c);vm.expectRevert();x.swap(p,false,int256(1 ether));}
  function test_door_wrapped_and_stocks() public {uint8[] memory n=new uint8[](4);(n[0],n[1],n[2],n[3])=(0,2,5,8);(address c,address k,)=against(n,0.3 ether);uint x=uni(bob,address(0),c,buyPath(c),2 ether,1);clean(c,k);uint b=uni(bob,c,address(0),sellPath(c),x,1);assertGt(b,1.7 ether);clean(c,k);}
  function test_door_rewards_are_collected_first() public {(address c,address k,)=against(seven(),0.2 ether);assertGt(CC(k).claimMask(),0);for(uint i;i<3;i++){uint x=uni(bob,address(0),c,buyPath(c),2 ether,1);clean(c,k);assertGt(uni(bob,c,address(0),sellPath(c),x/2,1),0.5 ether);clean(c,k);vm.warp(block.timestamp+1 hours);}}
  function test_door_existing_basket() public {(address k,PoolKey[][] memory r)=lonely();One.Launch memory l=lnch("EXI",0);l.pair=k;l.routes=r;l.shares=1 ether*1e18/value(k,1e18)*95/100;PosyLauncher.Basket memory b;vm.prank(ash);(address c,,)=o.launch{value:1.1 ether}(l,b);uint x=uni(bob,address(0),c,buyPath(c),1 ether,1);assertGt(uni(bob,c,address(0),sellPath(c),x,1),0.8 ether);clean(c,k);}
  // --- people who try things
  function test_door_nobody_else() public {(address c,address k,PoolKey[][] memory r)=against(six(),0.2 ether);PoolKey memory p=d.keyOf(c);vm.expectRevert(Base.Unauthorized.selector);d.open(c,k,30000,r);vm.expectRevert(Base.Unauthorized.selector);d.mark(c);vm.expectRevert(Base.Unauthorized.selector);d.gather(r,new uint256[](6),1);vm.expectRevert(Base.Unauthorized.selector);d.unlockCallback(abi.encode(c,uint8(1),uint160(0),bob,uint256(0)));vm.expectRevert(Base.Unauthorized.selector);d.beforeSwap(bob,p,Door.SwapParams(true,-1e18,0),"");vm.expectRevert(Door.NotHere.selector);d.poke(NV);
    p.fee=500;vm.expectRevert();PM.initialize(p,1<<96);p=d.keyOf(c);Lp x=new Lp(PM);vm.deal(address(x),50 ether);vm.expectRevert();x.add(p,-887200,887200,1e9);}
  /// A coin that is inside another one: bought through its door by Montra's zap; the outer coin has no door, and still launches and trades.
  function test_door_a_coin_inside_a_coin() public {(address c,,)=against(six(),0.2 ether);PosyLauncher.Basket memory b;b.name="IN";b.symbol="IN";b.shares=5e18;b.legs=new PosyLauncher.Leg[](2);b.legs[0]=PosyLauncher.Leg(c,one(d.keyOf(c)),0.5 ether,1,false,new PoolKey[][](0));b.legs[1]=PosyLauncher.Leg(SP,hp(SP),0.5 ether,1,false,new PoolKey[][](0));One.Launch memory l=lnch("OUT",0);l.routes=order(b.legs);vm.prank(ash);(address c2,address k2,)=o.launch{value:1.01 ether}(l,b);(address pr,,,)=d.wayOf(c2);assertEq(pr,address(0));
    vm.prank(bob);uint g=o.buy{value:1 ether}(c2,2e18,l.routes,1,bob,block.timestamp);assertGt(g,0);vm.prank(bob);assertGt(o.sell(c2,g,l.routes,0,1,bob,block.timestamp),0.2 ether);assertEq(T(k2).balanceOf(address(o)),0);}
  /// One token inside stops moving: the door shuts, Posy's own way out still works, and nothing is lost meanwhile.
  function test_door_a_frozen_token_shuts_only_the_door() public {(address c,address k,PoolKey[][] memory r)=against(six(),0.2 ether);uint x=uni(bob,address(0),c,buyPath(c),1 ether,1);address[] memory a=CC(k).assets();vm.mockCallRevert(a[2],abi.encodeWithSelector(0xa9059cbb),"frozen");(bool ok,)=address(this).call(abi.encodeCall(this.tryUni,(bob,c,x)));assertFalse(ok);r[2]=new PoolKey[](0);vm.prank(bob);assertGt(o.sell(c,x,r,1<<2,1,bob,block.timestamp),0.5 ether);}
  function tryUni(address w,address c,uint256 v) external returns(uint256){return uni(w,c,address(0),sellPath(c),v,1);}
  function test_door_wrong_routes_stop_the_launch() public {(,PoolKey[] memory p,,)=Legs.at(17);One.Launch memory l=lnch("BAD",0);address x=other();PosyLauncher.Basket memory b=legsOf(x);l.routes=order(b.legs);l.routes[1]=p;vm.prank(ash);vm.expectRevert(Door.BadRoute.selector);o.launch{value:1.21 ether}(l,b);l.routes=new PoolKey[][](2);vm.prank(ash);vm.expectRevert(Door.BadRoute.selector);o.launch{value:1.21 ether}(l,b);
    l.routes=new PoolKey[][](0);uint s0;vm.prank(ash);(address c,,)=o.launch{value:1.2 ether}(l,b);s0=T(c).balanceOf(address(d));assertEq(s0,0);vm.expectRevert(Door.NotHere.selector);d.poke(c);}
  function test_door_wrapped_hype_takes_no_detour() public {PosyLauncher.Basket memory b=legsOf(W);b.legs[2].path=new PoolKey[](0);One.Launch memory l=lnch("LOOP",0);l.routes=order(b.legs);uint i;for(uint j;j<3;j++)if(l.routes[j].length==0)i=j;l.routes[i]=new PoolKey[](2);l.routes[i][0]=l.routes[i][1]=hp(NV)[0];vm.prank(ash);vm.expectRevert(Door.BadRoute.selector);o.launch{value:1.21 ether}(l,b);}
  /// Donated money goes to nobody in particular: it cannot be used to stop or bend a trade.
  function test_door_gifts_change_nothing() public {(address c,address k,)=against(six(),0.2 ether);uint q=qt(address(0),buyPath(c),1 ether);vm.deal(address(d),address(d).balance+3 ether);address[] memory a=CC(k).assets();for(uint i;i<a.length;i++)deal(a[i],address(d),1e18);assertEq(uni(bob,address(0),c,buyPath(c),1 ether,1),q);uint x=T(c).balanceOf(bob);assertGt(uni(bob,c,address(0),sellPath(c),x,1),0.7 ether);}
  function test_door_early_fee_tokens() public {address x=other();PosyLauncher.Basket memory b=legsOf(x);One.Launch memory l=lnch("EAR",0);l.routes=order(b.legs);vm.prank(ash);(address c,address k,)=o.launch{value:1.21 ether}(l,b);uint g=uni(bob,address(0),c,buyPath(c),1 ether,1);assertGt(uni(bob,c,address(0),sellPath(c),g,1),0.5 ether);clean(c,k);}
  /// a token with switches in the basket: it calls back in the middle of a trade, takes a tax, or stops
  function strange() internal returns(Odd t,address c,address k,PoolKey[][] memory r){Lp lp=new Lp(PM);vm.deal(address(lp),1000 ether);t=new Odd();t.transfer(address(lp),1e27);PoolKey memory q=PoolKey(address(0),address(t),3000,60,address(0));PM.initialize(q,TickMath.getSqrtPriceAtTick(0));lp.add(q,-60000,60000,100e18);
    PosyLauncher.Basket memory b=legsOf(address(t));b.legs[2].path=one(q);One.Launch memory l=lnch("ODDLY",0);l.routes=order(b.legs);r=l.routes;vm.prank(ash);(c,k,)=o.launch{value:1.21 ether}(l,b);}
  function test_door_a_token_that_calls_back() public {(Odd t,address c,address k,PoolKey[][] memory r)=strange();bytes[5] memory x;PoolKey memory p=d.keyOf(c);x[0]=abi.encodeCall(IPM.swap,(p,SwapParams(true,-1e15,4295128740),""));x[1]=abi.encodeCall(IPM.swap,(p,SwapParams(false,-1e18,1461446703485210103287273052203988822378723970341),""));x[2]=abi.encodeCall(Door.poke,(c));x[3]=abi.encodeCall(Door.gather,(r,new uint256[](3),1));x[4]=abi.encodeCall(Door.open,(c,k,30000,r));
    for(uint i;i<5;i++)for(uint j;j<2;j++){uint s=vm.snapshotState();uint g=j==0?0:uni(bob,address(0),c,buyPath(c),1 ether,1);t.arm(i<2?address(PM):address(d),x[i]);j==0?uni(bob,address(0),c,buyPath(c),1 ether,1):uni(bob,c,address(0),sellPath(c),g,1);assertTrue(t.hitTried());assertFalse(t.hitOk());clean(c,k);vm.revertToState(s);}}
  function test_door_a_token_that_taxes_or_stops() public {(Odd t,address c,address k,)=strange();uint g=uni(bob,address(0),c,buyPath(c),1 ether,1);uint h=bob.balance;t.set(500,false);(bool ok,)=address(this).call(abi.encodeCall(this.tryBuy,(bob,c,1 ether)));assertFalse(ok);assertEq(bob.balance,h);uint s=vm.snapshotState();assertGt(uni(bob,c,address(0),sellPath(c),g,1),0.5 ether);clean(c,k);vm.revertToState(s);t.set(0,true);(ok,)=address(this).call(abi.encodeCall(this.tryUni,(bob,c,g)));assertFalse(ok);assertEq(T(c).balanceOf(bob),g);}
  function tryBuy(address w,address c,uint256 v) external returns(uint256){return uni(w,address(0),c,buyPath(c),v,1);}
  /// Two hundred odd steps of chance: buys and sells through the door and through Posy, in any size and order. Nobody comes out ahead and nothing sticks.
  function test_door_walk() public {(address c,address k,PoolKey[][] memory r)=against(six(),0.2 ether);vm.deal(bob,1000 ether);uint seed=uint(keccak256("posy"));uint most;
    for(uint i;i<24;i++){seed=uint(keccak256(abi.encode(seed)));uint v=10**(14+seed%5)*(1+(seed>>8)%30);uint h=T(c).balanceOf(bob);
      if(seed>>16&1==0||h==0){if(seed>>17&3==0){uint sh=v*1e18/_val(k,r)*85/100;vm.prank(bob);o.buy{value:v*2}(c,sh,r,1,bob,block.timestamp);}else uni(bob,address(0),c,buyPath(c),v,1);}
      else{uint x=h/(1+(seed>>20)%4);if(seed>>17&3==0){vm.prank(bob);o.sell(c,x,r,0,1,bob,block.timestamp);}else uni(bob,c,address(0),sellPath(c),x,1);}
      (,,uint kept,)=d.wayOf(c);if(kept>most)most=kept;clean2(c,k);assertEq(address(o).balance,0);}
    uint left=T(c).balanceOf(bob);if(left>0)uni(bob,c,address(0),sellPath(c),left,1);assertLt(bob.balance,1000 ether);emit log_named_decimal_uint("lost to fees",1000 ether-bob.balance,18);emit log_named_decimal_uint("most ever kept",most,18);}
  // --- the composite's own pool, opened for nothing
  function side(address k) internal pure returns(PoolKey memory){return PoolKey(address(0),k,10000,200,address(0));}
  function sideLiq(address k) internal view returns(uint128){return uint128(uint256(PM.extsload(bytes32(uint256(keccak256(abi.encode(keccak256(abi.encode(side(k))),uint256(6))))+3))));}
  function sideAt(address k,PoolKey[][] memory r) internal view {assertApproxEqRel(at(side(k),1e18),_val(k,r),0.0001e18);}
  function test_door_side_pool_opens_for_nothing() public {(address c,address k,PoolKey[][] memory r)=against(six(),0.2 ether);assertEq(sideLiq(k),0);sideAt(k,r);
    // the tokens inside move, the empty pool is brought back by anybody, at no cost to anybody
    (address u,PoolKey[] memory p,,)=Legs.at(17);uni(amy,address(0),u,_out(p),200 ether,1);uint h=address(d).balance;vm.prank(kid);d.level(c,0);assertEq(address(d).balance,h);sideAt(k,r);d.level(c,0);clean(c,k);
    // the first liquidity goes in at the right price and then the pool is left alone
    uint g=0.5 ether*1e18/_val(k,r);Lp x=new Lp(PM);vm.deal(address(x),5 ether);deal(k,address(x),g*2);x.add(side(k),-887200,887200,int256(uint256(1e17)));assertGt(sideLiq(k),0);uint160 q=uint160(px(side(k)));d.level(c,0);x.swap(side(k),true,-int256(0.01 ether));q=uint160(px(side(k)));vm.expectRevert(Door.NotEmpty.selector);d.level(c,0);assertEq(px(side(k)),q);}
  function test_door_side_pool_opened_first_by_a_stranger() public {uint s=vm.snapshotState();(,address k,)=against(six(),0.2 ether);vm.revertToState(s);PM.initialize(side(k),1<<96);(address c,address k2,PoolKey[][] memory r)=against(six(),0.2 ether);assertEq(k,k2);sideAt(k,r);d.level(c,0);}
  /// Somebody's own liquidity in the way is never traded against, and never stops a launch.
  function test_door_side_pool_wall_does_not_stop_a_launch() public {uint s=vm.snapshotState();(,address k,)=against(six(),0.2 ether);vm.revertToState(s);PM.initialize(side(k),TickMath.getSqrtPriceAtTick(-200000));Lp x=new Lp(PM);vm.deal(address(x),500 ether);x.add(side(k),-100000,-90000,int256(uint256(1e18)));uint h=address(x).balance;(address c,address k2,)=against(six(),0.2 ether);assertEq(k,k2);assertGt(T(c).balanceOf(ash),0);assertEq(address(x).balance,h);assertGt(uni(bob,address(0),c,buyPath(c),1 ether,1),0);}
  function test_door_side_pool_nobody_without_a_door() public {vm.expectRevert(Door.NotHere.selector);d.level(NV,0);(address k,PoolKey[][] memory r)=lonely();One.Launch memory l=lnch("EXI",0);l.pair=k;l.routes=r;l.shares=1 ether*1e18/value(k,1e18)*95/100;PosyLauncher.Basket memory b;vm.prank(ash);o.launch{value:1.1 ether}(l,b);assertEq(px(side(k)),0,"a basket people already have is left as it is");}
  /// A stranger puts specks in the empty pool at a wrong price, on either side of the right one. Anybody undoes it for next to nothing.
  function _jam(bool high) internal returns(address c,address k,PoolKey[][] memory r){(c,k,r)=against(six(),0.2 ether);Lp x=new Lp(PM);vm.deal(address(x),50 ether);deal(k,address(x),10e18);uint160 p=uint160(px(side(k)));PM.unlock(abi.encode(side(k),int256(0),int256(-1),!high,high?p*3/2:p*2/3,int24(0),int24(0)));x.add(side(k),-887200,887200,1e6);assertGt(sideLiq(k),0);}
  function unlockCallback(bytes calldata b) external override returns(bytes memory){(PoolKey memory k,,int256 a,bool z,uint160 to,,)=abi.decode(b,(PoolKey,int256,int256,bool,uint160,int24,int24));PM.swap(k,SwapParams(z,a,to),"");return "";}
  function test_door_side_pool_specks_above() public {(address c,address k,PoolKey[][] memory r)=_jam(true);vm.expectRevert(Door.NotEmpty.selector);d.level(c,0);uint h=kid.balance;uint b=address(d).balance;vm.prank(kid);d.level{value:0.01 ether}(c,0);assertGt(h-kid.balance,0);assertLt(h-kid.balance,1e9);assertEq(address(d).balance,b);sideAt(k,r);clean(c,k);}
  function test_door_side_pool_specks_below() public {(address c,address k,PoolKey[][] memory r)=_jam(false);deal(k,kid,1e18);vm.prank(kid);vm.expectRevert();d.level(c,1e15);vm.startPrank(kid);T(k).approve(address(d),1e15);d.level(c,1e15);vm.stopPrank();assertGt(T(k).balanceOf(kid),1e18-1e9);sideAt(k,r);clean(c,k);}
  /// With real money in the pool the caller trades up to the fair price and no further, with their own money and for their own gain.
  function test_door_side_pool_with_real_money() public {(address c,address k,PoolKey[][] memory r)=against(six(),0.2 ether);Lp x=new Lp(PM);vm.deal(address(x),50 ether);deal(k,address(x),1000e18);x.add(side(k),-500000,500000,int256(uint256(5e18)));x.swap(side(k),false,-int256(3e18));uint h=kid.balance;uint n=T(k).balanceOf(kid);vm.prank(kid);d.level{value:20 ether}(c,0);uint paid=h-kid.balance;uint got=T(k).balanceOf(kid)-n;sideAt(k,r);assertGt(got*_val(k,r)/1e18,paid,"bought below what it is worth");assertLt(paid,20 ether);clean(c,k);
    x.swap(side(k),true,-int256(2 ether));deal(k,kid,50e18);vm.startPrank(kid);T(k).approve(address(d),type(uint256).max);h=kid.balance;n=T(k).balanceOf(kid);d.level{value:1 ether}(c,n);vm.stopPrank();paid=n-T(k).balanceOf(kid);assertGt(kid.balance-h,paid*_val(k,r)/1e18,"sold above what it is worth");sideAt(k,r);assertEq(T(k).balanceOf(address(d)),0);clean(c,k);x.swap(side(k),true,-int256(0.01 ether));vm.prank(bob);vm.expectRevert();d.level(c,1e18);}

  // Create two liquid composites on the fork, each with its own starting mix.
  function seededBasket(string memory symbol, uint256 stockAmount) internal returns (address k) {
    PosyLauncher.Coin memory emptyCoin;
    PosyLauncher.Basket memory b = basket(symbol, 10e18, 0.3 ether);
    b.legs[0].hype = stockAmount;
    vm.prank(amy);
    (, k) = tw.launch{value: 1 ether}(emptyCoin, b);
    assertTrue(CF.isComposite(k));
  }

  function test_twelve_picks_with_two_composites() public {
    address first = seededBasket("FIRST", 0.2 ether);
    address second = seededBasket("SECOND", 0.3 ether);
    assertTrue(first != second);

    PosyLauncher.Leg[] memory picks = new PosyLauncher.Leg[](12);
    // WHYPE, USDC, wNVDAx, wSPYx, MONTRA, BLOB, LEASH, CHAMELEON, PURR, UNSEEN.
    uint8[10] memory ids = [0, 2, 5, 6, 4, 11, 12, 14, 16, 17];
    for (uint256 i; i < ids.length; ++i) {
      (address token, PoolKey[] memory path,,) = Legs.at(ids[i]);
      picks[i] = PosyLauncher.Leg(token, path, 0.1 ether, 1, false, new PoolKey[][](0));
    }
    picks[10] = PosyLauncher.Leg(first, one(lk.keyOf(first)), 0.02 ether, 1, false, new PoolKey[][](0));
    picks[11] = PosyLauncher.Leg(second, one(lk.keyOf(second)), 0.02 ether, 1, false, new PoolKey[][](0));

    One.Launch memory l = lnch("MIX12", 0);
    l.routes = order(picks);
    vm.prank(ash);
    (address coinAddress, address quote,) = o.launch{value: 1.05 ether}(l, only(picks, 1e18, 0));
    assertTrue(CF.isComposite(quote));
    assertEq(CC(quote).assets().length, 12);
    for (uint256 i; i < picks.length; ++i) {
      assertGt(T(picks[i].token).balanceOf(quote), 0, "missing constituent");
    }

    uint256 supply = T(quote).totalSupply();
    vm.prank(bob);
    uint256 bought = o.buy{value: 1 ether}(coinAddress, 0.1 ether, l.routes, 1, bob, block.timestamp);
    assertGt(bought, 0);
    assertEq(T(coinAddress).balanceOf(bob), bought);
    assertGt(T(quote).totalSupply(), supply);
    vm.prank(bob);
    assertGt(o.sell(coinAddress, bought, l.routes, 0, 1, bob, block.timestamp), 0);
  }
}
