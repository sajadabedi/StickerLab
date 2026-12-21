#include <metal_stdlib>
using namespace metal;
constexpr sampler linearFilter(coord::normalized, filter::linear);
float distanceAt(texture2d<half> sheet, float2 p) {
    return (1.0-float(sheet.sample(linearFilter,clamp(p,.001,.999)*.5+float2(.5,0)).a))*127.5;
}
float cut(texture2d<half> sheet,float2 p,float width,float aa) {
    // Smooth tiny fluctuations in the raster contour before thresholding.
    float2 e=float2(.0025,0);
    float d=(4*distanceAt(sheet,p)+distanceAt(sheet,p+e)+distanceAt(sheet,p-e)
             +distanceAt(sheet,p+e.yx)+distanceAt(sheet,p-e.yx))*.125;
    return smoothstep(-aa,aa,width-d);
}
[[stitchable]] half4 laminate(float2 pos, half4 input, float side, texture2d<half> sheet,
                             float2 tilt, float4 finish, float4 geometry, float4 frame) {
    float2 p=pos/side;
    float width=geometry.x, peel=geometry.y, angle=geometry.z;
    float pixel=max(.0005, fwidth(p.x));
    float aa=max(.85, .65*pixel*1024);
    float cover=cut(sheet,p,width,aa);
    float2 uv=clamp(p,.001,.999)*.5;
    float4 ink=float4(sheet.sample(linearFilter,uv));
    float3 tex=float3(sheet.sample(linearFilter,uv+float2(0,.5)).rgb);
    float3 base=ink.rgb+(1-ink.a)*float3(.986);
    float2 axis=float2(cos(angle),sin(angle));
    float t=dot(p-.5,axis)+dot(tilt,float2(.48,.31))+.035*(tex.b-.5);
    float response=smoothstep(.015,.52,length(tilt));
    float3 spectrum=.55+.45*cos(6.283185*(t*1.15+float3(0,.67,.34)));
    float band=pow(max(0.,cos(6.*t-1.)),4.);
    float glint=pow(max(0.,cos(14.*t+tex.r*4.)),6.)*tex.g;
    float gloss=finish.z*(.27*band+.36*exp(-180*powr(abs(t+.26),2.)));
    float shine=finish.y*glint*mix(.045,1.65,response)+gloss*mix(.12,1.,response);
    float3 colour=mix(base,spectrum,finish.x*(.22+.44*band)*mix(.12,1.,response)*mix(.14,1.,ink.a));
    colour+=shine+finish.w*(tex.r-.5);
    float edge=distanceAt(sheet,p);
    colour+=.08*smoothstep(width-6,width,edge);
    colour-=.045*exp(-.25*abs(edge-width+7));
    float front=cover;
    if(peel>0) {
        float depth=(geometry.w-dot(p-.5,frame.xy))*.70710678;
        float crease=smoothstep(-pixel,pixel,depth);
        float d=max(0.,depth);
        // Reflect both the silhouette and the printed ink, bending only near the crease.
        float2 q=p+frame.xy*(1.41421356*d+.016*(1.-exp(-d*45.))*(1.-smoothstep(.6,1.,peel)));
        float flap=cut(sheet,q,width,aa);
        float4 printBack=float4(sheet.sample(linearFilter,clamp(q,.001,.999)*.5));
        float3 back=mix(float3(.97),printBack.rgb+(1-printBack.a),.48);
        back*=1.-.21*exp(-45*d);
        back+=.10*exp(-1200*(d-.044)*(d-.044));
        float cast=smoothstep(-18.,18.,width-distanceAt(sheet,q-.019*frame.xy));
        colour*=1.-frame.w*cast*smoothstep(.0,.035,d);
        float opacity=flap+cover*(1.-flap);
        colour=(back*flap+colour*cover*(1.-flap))/max(.0001,opacity);
        front=crease*opacity;
    }
    return half4(half3(saturate(colour)*front),half(front));
}

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(float2 p) {
    float v = 0.0;
    float amp = 0.5;
    for (int i = 0; i < 4; i++) {
        v += amp * valueNoise(p);
        p = p * 2.03 + float2(17.1, 31.7);
        amp *= 0.5;
    }
    return v;
}

[[stitchable]] half4 residue(float2 pos, half4 input, float side, texture2d<half> sheet,
                             float2 tilt, float4 params, float4 dirSeed) {
    float2 p = pos / side;
    float width = params.x;
    float d = distanceAt(sheet, p);
    float footprint = smoothstep(-2.0, 6.0, (width - 4.0) - d);
    if (footprint <= 0.001) { return half4(0); }

    float2 pull = normalize(dirSeed.xy + float2(0.0001, 0.0));
    float2 perp = float2(-pull.y, pull.x);
    float seed = dirSeed.z;

    float edgeBand = smoothstep(width - 34.0, width - 8.0, d) * footprint;
    float2 stretched = float2(dot(p - 0.5, pull) * 4.2, dot(p - 0.5, perp) * 8.4);
    float blotch = fbm(stretched + float2(seed * 7.3, seed * 13.1));
    float fine = fbm(p * 26.0 + float2(seed * 19.7, seed * 5.3));

    float field = blotch * 0.74 + fine * 0.22 + edgeBand * 0.24;
    float glueMask = smoothstep(0.45, 0.70, field) * footprint;
    float paperMask = smoothstep(0.67, 0.76, field) * footprint;
    float paperRim = smoothstep(0.60, 0.67, field) * (1.0 - paperMask) * footprint;

    float sheen = pow(max(0.0, dot(normalize(float2(fine - 0.5, blotch - 0.5) + 0.001),
                                   normalize(tilt + float2(0.25, 0.35)))), 3.0) * 0.14;
    float3 glueCol = float3(0.83, 0.825, 0.81) + sheen;
    float glueAlpha = glueMask * (0.28 + 0.20 * fine);

    float3 paperCol = float3(0.985, 0.982, 0.976);
    float paperAlpha = paperMask * 0.82;
    float rimAlpha = paperRim * 0.26;

    float alpha = saturate(glueAlpha + rimAlpha + paperAlpha * (1.0 - glueAlpha * 0.3));
    float3 col = mix(glueCol, float3(0.76, 0.755, 0.74), saturate(rimAlpha / max(0.001, alpha)));
    col = mix(col, paperCol, paperMask * 0.9);

    return half4(half3(saturate(col) * alpha), half(alpha));
}
