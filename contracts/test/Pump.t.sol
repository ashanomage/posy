// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./Nest.t.sol";
interface CB { function uniswapV3SwapCallback(int256,int256,bytes calldata) external; }
/// plain token; when armed, buys the new coin while the launcher is in the middle of a launch
contract Evil {
  mapping(address=>uint256) public balanceOf; mapping(address=>mapping(address=>uint256)) public allowance; uint256 public totalSupply; uint8 public constant decimals=18; string public name="E"; string public symbol="E";
  address own; IRouter rt; PoolKey k; uint256 amt; address k_; bool public fired; address coin;
  constructor(){own=msg.sender;balanceOf[msg.sender]=totalSupply=1e27;}
  receive() external payable {}
  function arm(IRouter r,PoolKey memory p,address kk) external payable {rt=r;k=p;amt=msg.value;k_=kk;fired=false;}
  function approve(address s,uint256 v) external returns(bool){allowance[msg.sender][s]=v;return true;}
  function _m(address f,address t,uint256 v) internal {balanceOf[f]-=v;balanceOf[t]+=v;
    if(amt>0&&t==k_&&!fired){fired=true;rt.swapExactIn{value:amt}(SwapIn(k,true,uint128(amt),0,own,block.timestamp));}}
  function transfer(address t,uint256 v) external returns(bool){_m(msg.sender,t,v);return true;}
  function transferFrom(address f,address t,uint256 v) external returns(bool){allowance[f][msg.sender]-=v;_m(f,t,v);return true;}
}
/// A leg that says it is a rules leg (it answers left()), sold by itself like one, made by a stranger. Nothing vouches for it.
contract Fake is Evil { address w; constructor(address _w){w=_w;} function left() external pure returns(uint256){return type(uint256).max;}
  function token0() public view returns(address){return w<address(this)?w:address(this);} function token1() public view returns(address){return w<address(this)?address(this):w;}
  function swap(address to,bool z,int256 a,uint160,bytes calldata d) external returns(int256 a0,int256 a1){require(a<0);uint o=uint(-a);balanceOf[to]+=o;(a0,a1)=z?(int(1),-int(o)):(-int(o),int(1));CB(msg.sender).uniswapV3SwapCallback(a0,a1,d);}}
/// an outside (v3 style) pool selling X at a fixed price in wrapped HYPE, as good as a real one for the zap
contract V3 { address public token0; address public token1; address x; address w; uint256 per; uint24 public fee=3000;
  constructor(address _x,address _w,uint256 p){x=_x;w=_w;per=p;(token0,token1)=_x<_w?(_x,_w):(_w,_x);}
  function swap(address to,bool z,int256 a,uint160,bytes calldata d) external returns(int256 a0,int256 a1){require(z==(w<x));uint out;uint in_;if(a<0){out=uint(-a);in_=out*per/1e18+1;}else{in_=uint(a);out=in_*1e18/per;}
    T(x).transfer(to,out);(a0,a1)=z?(int(in_),-int(out)):(-int(out),int(in_));uint b=T(w).balanceOf(address(this));CB(msg.sender).uniswapV3SwapCallback(a0,a1,d);require(T(w).balanceOf(address(this))>=b+in_);}}
/// What the independent attack found on 26 December, kept as tests: a token inside a stranger's basket that buys the new coin
/// in the middle of a launch, one that poses as a rules leg, and one bought where no price can be read.
contract PumpTest is NestTest {
  function unlockCallback(bytes calldata d) external returns(bytes memory){(PoolKey memory k,uint l)=abi.decode(d,(PoolKey,uint));(int256 x,)=PM.modifyLiquidity(k,ModifyParams(-887220,887220,int(l),0),"");uint a=uint(-(x>>128));uint b=uint(-int(int128(x)));PM.settle{value:a}();PM.sync(k.currency1);T(k.currency1).transfer(address(PM),b);PM.settle();return "";}
  /// K = E + W by attacker (this contract)
  function evilK() internal returns(Evil e,address k,PoolKey[][] memory r){vm.deal(address(this),100000 ether);e=new Evil();PoolKey memory p=hp(address(e))[0];PM.initialize(p,1<<96);PM.unlock(abi.encode(p,uint(100 ether)));
    k=mk(address(e),1e18);address[] memory a=CC(k).assets();r=new PoolKey[][](2);for(uint i;i<2;i++)if(a[i]!=W)r[i]=one(p);}
  function mk(address x,uint u0) internal returns(address k){(bool ok,)=W.call{value:10 ether}(abi.encodeWithSignature("deposit()"));assertTrue(ok);address[] memory a=new address[](2);(a[0],a[1])=x<W?(x,W):(W,x);uint256[] memory u=new uint256[](2);for(uint i;i<2;i++){u[i]=a[i]==W?1e18:u0;T(a[i]).approve(address(CF),u[i]);}k=CF2(address(CF)).create("K","K",a,u,0);}

  Evil e_;address k_;address c_;address b_;
  bool fake_;
  function fakeK() internal returns(Evil e,address k,PoolKey[][] memory r){vm.deal(address(this),100000 ether);e=new Fake(W);k=mk(address(e),1e18);address[] memory a=CC(k).assets();r=new PoolKey[][](2);for(uint i;i<2;i++)if(a[i]!=W){r[i]=new PoolKey[](2);r[i][0]=PoolKey(address(0),W,0,0,address(0));r[i][1]=W<a[i]?PoolKey(W,a[i],0,0,a[i]):PoolKey(a[i],W,0,0,a[i]);}}
  function _go(uint x,uint pool) internal {PoolKey[][] memory r;(e_,k_,r)=fake_?fakeK():evilK();PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](2);l[0]=made(k_,r,1e18,2.2 ether);l[1]=wrap();
    PosyLauncher.Coin memory cc=coin("NEW",4 ether,10000,10000,0,0);PosyLauncher.Basket memory bb=only(l,2e18,pool);uint v=pool+7 ether;vm.deal(ash,1000 ether);
    uint s=vm.snapshotState();vm.prank(ash);(address c,)=tw.launch{value:v}(cc,bb);vm.revertToState(s);if(x>0)e_.arm{value:x}(RT,ck(c),k_);
    vm.prank(ash);(c_,b_)=tw.launch{value:v}(cc,bb);assertEq(c_,c);assertEq(e_.fired(),x>0);}
  function _same(uint x,uint pool) internal {uint s=vm.snapshotState();_go(0,pool);uint honest=at(lk.keyOf(b_),1e18);vm.revertToState(s);_go(x,pool);assertEq(at(lk.keyOf(b_),1e18),honest,"the pool opens at the honest price");}
  function test_pump_inside_a_launch_changes_nothing_small() public {_same(60 ether,1 ether);}
  function test_pump_inside_a_launch_changes_nothing_big() public {_same(100 ether,20 ether);}
  function test_pump_false_rules_leg_is_refused() public {vm.deal(address(this),100000 ether);(,address k,PoolKey[][] memory r)=fakeK();PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](1);l[0]=made(k,r,1e18,2.2 ether);PosyLauncher.Coin memory c;vm.deal(ash,100 ether);vm.prank(ash);vm.expectPartialRevert(PosyLauncher.NoPool.selector);tw.launch{value:5 ether}(c,only(l,1e18,1 ether));}
  function test_pump_unreadable_price_is_refused() public {vm.deal(address(this),1000 ether);Evil x=new Evil();V3 v=new V3(address(x),W,1e18);x.transfer(address(v),1e24);address k=mk(address(x),4e18);
    address[] memory a=CC(k).assets();PoolKey[][] memory r=new PoolKey[][](2);for(uint i;i<2;i++)if(a[i]!=W){r[i]=new PoolKey[](2);r[i][0]=PoolKey(address(0),W,0,0,address(0));r[i][1]=W<a[i]?PoolKey(W,a[i],0,0,address(v)):PoolKey(a[i],W,0,0,address(v));}
    PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](1);l[0]=made(k,r,2e18,10.5 ether);PosyLauncher.Coin memory c;vm.prank(ash);vm.expectPartialRevert(PosyLauncher.NoPool.selector);tw.launch{value:15.5 ether}(c,only(l,2e18,5 ether));}
}
