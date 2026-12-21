shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 finish: source_color;
uniform sampler2D grit: source_color, filter_linear_mipmap_anisotropic;
uniform float metal;
uniform float gloss;
uniform float lamp;
uniform bool tire;
uniform bool paint;
uniform float buildup : hint_range(0.,1.) = 0.;
// Wheel-local contact direction, loaded deflection and free sidewall width.
// Hubs and body parts retain the zero default, including on a shared material.
instance uniform vec4 profile = vec4(0.);
varying vec3 pos;
varying vec3 axis;
void vertex(){
    pos=VERTEX;
    axis=NORMAL;
    if(tire && (profile.z>0. || profile.w!=0.)){
        float radius=length(VERTEX.yz);
        float sidewall=smoothstep(.628,.747,radius);
        float down=dot(VERTEX.yz,profile.xy)/max(.001,radius);
        float shoulder=smoothstep(.36,.94,down);
        // Broaden the patch without changing hub height or driving the knobs
        // below the specified radius. Keep the bead seated on its rim.
        float compression=profile.z*shoulder;
        float patch_shift=min(max(0.,1.-down),compression);
        VERTEX.yz+=profile.xy*(radius*patch_shift*sidewall);
        VERTEX.x*=1.+sidewall*(profile.w+.85*compression);
    }
}
void fragment(){
    vec3 weights=pow(abs(axis),vec3(4.));
    weights/=max(.001,dot(weights,vec3(1.)));
    vec3 p=pos*(tire?.63:1.94);
    vec3 sample_grit=vec3(texture(grit,p.yz).r,texture(grit,p.xz).r,texture(grit,p.xy).r);
    float mineral=dot(weights,sample_grit);
    float fine=texture(grit,p.yz*6.1+vec2(3.21,1.96)*p.x).g;
    float cavity=clamp(COLOR.r,.12,1.);
    float ground=tire ? .39+.5*smoothstep(.705,.899,length(pos.yz)) : 1.-smoothstep(.182,1.015,pos.y);
    float sand=ground*(tire?.456:.177)*smoothstep(.054,.46,mineral+.25*fine);
    sand+=.053*(1.-cavity);
    // Windborne fines collect on wheel arches, low sills and upward-facing
    // panels. The grain pattern is in rest coordinates, so it rides the car.
    float band=tire ? ground : 1.-smoothstep(.18,1.68,pos.y);
    float settled=.11+.34*band+.17*max(0.,axis.y)+.19*(1.-cavity);
    sand+=buildup*settled*smoothstep(.03,.36,mineral+.44*fine);
    float clean=clamp(sand*(1.-lamp),0.,.79);
    float speckle=.91+.20*fine+.13*mineral;
    vec3 surface=mix(finish.rgb*speckle,vec3(.289,.174,.083),clean);
    ALBEDO=surface*(.31+.69*cavity);
    METALLIC=metal*(1.-clean);
    ROUGHNESS=clamp(1.-gloss+.068*(fine-.32)+clean*.56,.13,.98);
    SPECULAR=.37;
    AO=cavity;
    EMISSION=lamp*finish.rgb;
    CLEARCOAT=(paint ? .58 : .025)*(1.-clean);
    CLEARCOAT_ROUGHNESS=.26;
}
