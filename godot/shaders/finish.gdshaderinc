// Value and analytic slope of the same solid noise field, without UV seams.
float lattice(vec3 p){
 vec3 q=fract(p*vec3(.1031,.1030,.0973));
 q+=dot(q,q.yzx+33.33);
 return fract((q.x+q.y)*q.z);
}
vec4 finishNoise(vec3 p){
 vec3 cell=floor(p),t=fract(p);
 vec3 u=t*t*(3.-2.*t),du=6.*t*(1.-t);
 float a=lattice(cell),b=lattice(cell+vec3(1,0,0));
 float c=lattice(cell+vec3(0,1,0)),d=lattice(cell+vec3(1,1,0));
 float e=lattice(cell+vec3(0,0,1)),f=lattice(cell+vec3(1,0,1));
 float g=lattice(cell+vec3(0,1,1)),h=lattice(cell+vec3(1,1,1));
 vec4 z=mix(vec4(a,b,c,d),vec4(e,f,g,h),u.z);
 vec2 y=mix(z.xy,z.zw,u.y);
 return vec4(du*vec3(y.y-y.x,mix(z.z-z.x,z.w-z.y,u.x),
             mix(mix(e-a,f-b,u.x),mix(g-c,h-d,u.x),u.y)),mix(y.x,y.y,u.x));
}

// Zero-mean microtexture. Skip each octave once its cells become subpixel.
vec4 microFinish(vec3 p){
 float footprint=max(length(dFdx(p)),length(dFdy(p)));
 const mat3 rotation=mat3(vec3(.36,.48,-.8),vec3(-.8,.6,0.),vec3(.48,.64,.6));
 p=rotation*p;
 vec4 detail=vec4(0.);
 for(int i=0;i<3;i++){
  if(footprint>=1.15)break;
  vec4 layer=finishNoise(p);
  layer.w-=.5;
  detail+=layer*(1.-smoothstep(.32,1.15,footprint));
  p=p*3.1+vec3(7.,13.,3.);
  footprint*=3.1;
 }
 return vec4(detail.xyz*rotation,detail.w);
}

vec3 rubber(vec3 n,vec3 viewDir,vec3 lightDir,float pattern,vec3 tint){
 vec3 p=n+vec3(pattern*37.,pattern*13.,pattern*61.);
 float pixel=length(fwidth(n));
 float fine=1.-smoothstep(.4,1.6,pixel*90.);
 vec4 grain=finishNoise(p*90.);
 vec4 micro=microFinish(p*360.);
 float patches=finishNoise(p*5.).w;
 // Interrupted abrasion along two oblique directions in object space.
 float scuffs=finishNoise(vec3(p.x*7.,dot(p,vec3(.32,.87,.38))*54.,p.z*9.)).w;
 float wear=smoothstep(.56,.84,patches)*smoothstep(.42,.86,scuffs)
            *(1.-smoothstep(.01,.04,pixel));
 float edge=abs(n.y)-.14;
 float aa=max(pixel*.45,.0001);
 float belt=1.-smoothstep(-aa,aa,edge);
 float trim=1.-smoothstep(.009,.009+aa,abs(edge));
 float groove=exp(-abs(edge)*42.);
 vec3 base=mix(tint*(.92+.08*pattern),vec3(.066,.081,.088),belt);
 base=mix(base,vec3(.94,.55,.15),trim*(1.-wear));
 base*=1.-.42*groove+.12*(patches-.5)+.16*fine*(grain.w-.5);
 base=mix(base,vec3(.47,.46,.42),wear*.62);
 vec3 slope=grain.xyz*fine*(.068+.065*belt)+vec3(0.,sign(edge*n.y)*groove*.18,0.);
 base*=1.+micro.w*(.23+.21*belt);
 slope+=micro.xyz*(.055+.055*belt);
 vec3 bump=normalize(n-slope+n*dot(n,slope));
 float top=dot(bump,lightDir);
 float rim=pow(1.-clamp(dot(n,viewDir),0.,1.),3.);
 vec3 halfway=normalize(lightDir+viewDir*.82);
 float spec=pow(max(0.,dot(bump,halfway)),mix(72.,18.,belt+wear*(1.-belt)));
 vec3 bounce=vec3(.12,.19,.28)*smoothstep(.6,1.,-top);
 vec3 diffuse=base*(vec3(.18+.69*smoothstep(-.65,.94,top))+bounce);
 return diffuse+spec*(.52-.31*belt)*(1.-.7*wear)+rim*vec3(.34,.42,.49);
}
