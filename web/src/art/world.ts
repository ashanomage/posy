// The place of the home page, from the sky down to the earth, drawn as one picture on the graphics card. A real sky by day and
// by night, a field of white tulips, and the ground under it. The camera only ever moves; nothing is cut.
export type Lens = { /** The height, in CSS pixels, of the horizon on the screen. */ horizon: number; /** The height of the ground's surface on the screen. */ ground: number; zoom: number; /** 0 sharp, 1 far out of focus. */ blur: number; n: number; t: number; ptr: [number, number]; wind: number; /** How bright the earth is: words lie over it on a phone. */ dim: number };
const V = `#version 300 es
in vec2 q;out vec2 p;void main(){p=vec2(q.x*.5+.5,.5-q.y*.5);gl_Position=vec4(q,0.,1.);}`;
const F = `#version 300 es
precision highp float;in vec2 p;out vec4 o;uniform vec2 res,fs,gs,ptr;uniform float dim,hz,gr,zoom,blur,n,t,wind,bx,dpr;uniform sampler2D sd,sn,fd,fn,ea;
float h(vec2 x){return fract(sin(dot(x,vec2(127.1,311.7)))*43758.5453);}
float ns(vec2 x){vec2 i=floor(x),f=fract(x);f=f*f*(3.-2.*f);return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+vec2(1,1)),f.x),f.y);}
float fb(vec2 x){return ns(x)*.55+ns(x*2.1+7.)*.3+ns(x*4.3+3.)*.15;}
void main(){vec2 s=p*res;s=(s-res*vec2(.5,.62))/zoom+res*vec2(.5,.62);float dusk=sin(3.14159*n);
 // sky: drifts, and its thin clouds change shape
 float sw=max(res.x*1.16,res.y*1.36),sh=sw*.7324;vec2 su=vec2((s.x-res.x*.5-ptr.x*10.)/sw+.5+sin(t*.006)*.05,1.-(hz-s.y+ptr.y*4.)/sh);vec2 wob=(vec2(fb(su*7.+t*.016),fb(su*7.+9.-t*.013))-.5)*.011*wind;float bl=blur*4.5;
 vec3 day=textureLod(sd,su+wob,bl).rgb,nit=textureLod(sn,su,bl*.8).rgb;float st=dot(nit,vec3(.33));nit*=1.+smoothstep(.42,.8,st)*.5*sin(t*2.2+h(floor(su*420.))*40.)*wind;
 float up=clamp((hz-s.y)/sh,0.,1.);nit=mix(vec3(.055,.06,.072),nit*.92,smoothstep(0.,.22,up));vec3 c=mix(day,nit,smoothstep(.12,.95,n));vec3 warm=mix(vec3(1.18,.62,.42),vec3(.62,.5,.72),smoothstep(0.,.75,up));c=mix(c,c*.42+warm*.62,dusk*.86);
 // field: rows lean in the wind, more the nearer they are, and the shade of clouds crosses them
 if(s.y>hz-14.){float d=clamp((s.y-hz)/(fs.y*.608),0.,1.);vec2 u=vec2((s.x-res.x*.5-ptr.x*(6.+d*34.))/fs.x+.5,(s.y-hz)/fs.y+.3915);float w=wind*d*d;u.x+=(sin(t*1.15+u.x*38.+d*6.)*.0011+sin(t*2.1+u.x*90.)*.0004)*w;u.y+=sin(t*1.4+u.x*55.)*.0005*w;
  vec4 a=textureLod(fd,u,bl+log2(max(1.,2048./(fs.x*zoom*dpr)))),b=textureLod(fn,u,bl+log2(max(1.,2048./(fs.x*zoom*dpr))));vec3 f=mix(a.rgb,b.rgb*.86,smoothstep(.1,.9,n));float dep=1./(d+.09);float sh2=fb(vec2((s.x-res.x*.5)/res.x*dep*.8+t*.028,dep*.7-t*.012));f*=mix(1.,.74+.4*smoothstep(.28,.62,sh2),.9*(1.-n*.55));f=mix(f,f*vec3(1.16,.78,.66),dusk*.8);c=mix(c,f,a.a);}
 // earth
 if(s.y>gr-gs.y*.24){vec2 u=vec2((s.x-bx)/gs.x+.5-ptr.x*4./gs.x,(s.y-gr)/gs.y+.245);if(u.y>.985)u.y=.985-(u.y-.985)*.6;vec4 e=textureLod(ea,vec2(1.-abs(1.-mod(u.x,2.)),u.y),bl);float deep=clamp((s.y-gr)/res.y,0.,1.);float sp=exp(-pow((s.x-bx)/(res.x*.17+90.),2.));vec3 k=e.rgb*mix(1.12,.8,n)*mix(.30,1.,sp)*dim*(1.-deep*.2);c=mix(c*(1.-smoothstep(gr-120.,gr+10.,s.y)*.55),k,smoothstep(.05,.6,e.a)*step(.0,u.y));}
 c+=(h(gl_FragCoord.xy+fract(t)*61.)-.5)*.018;o=vec4(c,1.);}`;
export const FIELD = 0.5625, EARTH = 0.5625;
export function createWorld(canvas: HTMLCanvasElement, onReady: () => void) {
  const gl = canvas.getContext("webgl2", { alpha: false, antialias: false, powerPreference: "high-performance" }); if (!gl) return null; let dead = false;
  const sh = (ty: number, s: string) => { const x = gl.createShader(ty)!; gl.shaderSource(x, s); gl.compileShader(x); return x; }, P = gl.createProgram()!; gl.attachShader(P, sh(gl.VERTEX_SHADER, V)); gl.attachShader(P, sh(gl.FRAGMENT_SHADER, F)); gl.linkProgram(P); if (!gl.getProgramParameter(P, gl.LINK_STATUS)) { console.info(gl.getProgramInfoLog(P)); return null; }
  gl.useProgram(P); const U = (n: string) => gl.getUniformLocation(P, n), u = Object.fromEntries(["res", "fs", "gs", "ptr", "hz", "gr", "zoom", "blur", "n", "t", "wind", "bx", "dpr", "dim"].map((k) => [k, U(k)])) as Record<string, WebGLUniformLocation>, b = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, b); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW); const loc = gl.getAttribLocation(P, "q"); gl.enableVertexAttribArray(loc); gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
  const ok = new Set<string>(), load = (name: string, unit: number, uni: string, wrap: boolean) => { const t = gl.createTexture(); gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(gl.TEXTURE_2D, t); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, 1, 1, 0, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array(name.includes("night") ? [16, 18, 22, 0] : [150, 185, 225, 0])); gl.uniform1i(U(uni), unit);
    return fetch(`/world/${name}.webp`).then((r) => { if (!r.ok) throw new Error(name); return r.blob(); }).then((x) => createImageBitmap(x, { premultiplyAlpha: "none", colorSpaceConversion: "none" })).then((i) => { if (dead) return; gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(gl.TEXTURE_2D, t); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, i); gl.generateMipmap(gl.TEXTURE_2D); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR); const w = wrap ? gl.MIRRORED_REPEAT : gl.CLAMP_TO_EDGE; gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, w); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, w); i.close(); ok.add(name); onReady(); }).catch(() => {}); };
  let W = 1, H = 1, q = 1;
  return {
    /** The light that is showing comes first; the other hour and the earth follow when the page is up. */
    load(night: boolean) { const sky: [string, number, string][] = night ? [["sky-night", 1, "sn"], ["field-night", 3, "fn"], ["field-day", 2, "fd"], ["sky-day", 0, "sd"]] : [["sky-day", 0, "sd"], ["field-day", 2, "fd"], ["field-night", 3, "fn"], ["sky-night", 1, "sn"]]; return Promise.all(sky.slice(0, 3).map(([a, i, k]) => load(a, i, k, true))).then(() => Promise.all([load("earth", 4, "ea", false), load(...sky[3], true)])); },
    ready: (night: boolean) => ok.has(night ? "field-night" : "field-day") && ok.has(night ? "sky-night" : "sky-day") && ok.has("field-day"),
    size(w: number, h: number, dpr: number) { W = w; H = h; q = dpr; canvas.width = Math.round(w * dpr); canvas.height = Math.round(h * dpr); gl.viewport(0, 0, canvas.width, canvas.height); },
    draw(l: Lens, bulb: number) { const f = fieldOf(W, H), g = earthOf(W, H); gl.uniform2f(u.res, W, H); gl.uniform2f(u.fs, f, f * FIELD); gl.uniform2f(u.gs, g, g * EARTH); gl.uniform2f(u.ptr, ...l.ptr); gl.uniform1f(u.hz, l.horizon); gl.uniform1f(u.gr, l.ground); gl.uniform1f(u.zoom, l.zoom); gl.uniform1f(u.blur, l.blur); gl.uniform1f(u.n, l.n); gl.uniform1f(u.t, l.t); gl.uniform1f(u.wind, l.wind); gl.uniform1f(u.bx, bulb); gl.uniform1f(u.dpr, q); gl.uniform1f(u.dim, l.dim); gl.drawArrays(gl.TRIANGLES, 0, 3); },
    destroy() { dead = true; gl.getExtension("WEBGL_lose_context")?.loseContext(); },
  };
}
/** How wide the field and the earth are drawn, so both always reach every edge. */
export const fieldOf = (w: number, h: number) => Math.max(w * 1.14, h * 1.72), earthOf = (w: number, h: number) => Math.max(w * 1.12, h * 2.3);
