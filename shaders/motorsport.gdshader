shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/lacquer.gdshaderinc"
#include "res://shaders/silhouette.gdshaderinc"
#include "res://shaders/grime.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 finish: source_color;
uniform sampler2D grit: source_color, filter_linear_mipmap_anisotropic;
uniform float metal;
uniform float gloss;
uniform float lamp;
uniform bool tire;
uniform bool paint;
// Linear coverage of body enamel, ivory lettering and vermilion accents.
// Exposed black vinyl is the remainder of the three coverage channels.
uniform bool printed;
uniform sampler2D ink : filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool rubber;
uniform bool relief;
uniform bool fabric;
// Wheel-local contact direction, loaded deflection and free sidewall width.
// Hubs and body parts retain the zero default, including on a shared material.
instance uniform float pickup = 0.;
instance uniform vec2 scrub = vec2(0.);
instance uniform vec4 profile = vec4(0.);
varying vec3 pos;
varying vec3 axis;
#include "res://shaders/graphics.gdshaderinc"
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
        VERTEX.x*=1.+sidewall*(profile.w+1.22*compression);
        VERTEX.x-=scrub.x*sidewall*shoulder*1.27;
        VERTEX.yz*=1.-.036*scrub.y*smoothstep(.92,1.,radius);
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
    float radius=length(pos.yz);
    Grime g=gather(pos,axis,cavity);
    float ground=tire ? .39+.50*smoothstep(.705,.899,radius) : 1.-smoothstep(.182,1.015,pos.y);
    float pockets=1.-smoothstep(.882,.97,radius);
    // The scan has a narrow linear range. Preserve its mean through the mips
    // and use the low-frequency sample to break up broad, dusty patches.
    vec2 area=vec2(p.z+.74*p.x,p.y-.47*p.x);
    float broad=texture(grit,area*.205).r;
    float fines=clamp((fine-.118)*17.,-.84,.84);
    float grit_mask=smoothstep(.106,.212,mineral*.56+broad*.44+.009*fines);
    float sand=ground*(tire?.129:.066)*grit_mask;
    if(tire){
        sand+=grit_mask*pickup*(.16+.79*pockets+.19*(1.-cavity));
    }
    // Packed fines lodge in recesses, with abrasion along the running edge.
    sand+=.091*(1.-cavity);
    float band=tire ? ground : 1.-smoothstep(.18,1.68,pos.y);
    float settled=.07+.42*band+.16*max(0.,axis.y)+.4*(1.-cavity);
    if(tire)settled*=.32+.66*pockets;
    sand+=g.dust*settled*(.21+.79*grit_mask);
    // Windblown oxide streaks and wheel-blasted scuffs follow a panel,
    // unlike world-projected noise that would slide as the vehicle moves.
    vec2 streak_uv=vec2(pos.z*.129+pos.x*.164,pos.y*.77+.024*pos.z);
    float streak=texture(grit,streak_uv).r;
    float exposure=(1.-smoothstep(.29,1.8,pos.y))*(.49+.51*abs(axis.x));
    float wear=paint ? .58 : tire ? .09 : .34;
    float scuff=smoothstep(.147,.198,streak);
    sand+=wear*(.038+.10*band+.167*exposure)*(.23+grit_mask+scuff*.32);
    float dust=clamp(sand*(1.-lamp),0.,.82)*(1.-.75*g.wet);
    float fleck=clamp((mineral-.15)*12.,-.65,.65);
    float speckle=1.+.112*fines+.14*fleck;
    // Blade wear follows the casting's local coordinates as the part moves.
    vec2 lathe=vec2(pos.y*1.7+pos.x,pos.z*13.+pos.y*1.4);
    float mill=clamp((texture(grit,lathe).g-.118)*22.,-.87,.87);
    float polish=metal*(1.-dust);
    vec3 base=finish.rgb;
    if(printed){
        vec3 layer=texture(ink,UV).rgb;
        base=vec3(.008,.013,.019)*max(0.,1.-dot(layer,vec3(1.))) +
             layer.r*finish.rgb+layer.g*vec3(.927,.906,.848)+layer.b*vec3(.976,.148,.018);
    }
    float rough=1.-gloss;
    if(paint){
        float nick=smoothstep(.173,.219,broad+.016*fleck)*scuff;
        base=mix(base,vec3(.119,.109,.088),nick*(.08+.58*exposure));
        rough+=.034+.121*scuff+.039*band;
    }
    if(rubber){
        base=max(base,vec3(.013,.013,.012))*(.84+.21*fleck);
        // Dust collects under the lip of a knob. Leave the crowns
        // exposed, even at high wheel speed, with rubber along each edge.
        float contact_edge=smoothstep(.91,1.,radius);
        float packing=clamp(.46*fines+.64*grit_mask+.51*(1.-cavity),0.,1.);
        dust=clamp(dust*(.61+.49*packing-.37*contact_edge)+.05*packing*(1.-g.wet),.0,.72);
        rough=.695+.072*pockets;
    }else if(relief){
        base=vec3(.091,.085,.075);
        rough=.66;
    }
    if(fabric){
        vec2 yarn=area*vec2(386.,365.);
        float rate=max(fwidth(yarn.x),fwidth(yarn.y));
        float weave=sin(yarn.x)*sin(yarn.y)*(1.-smoothstep(.39,2.7,rate));
        base*=1.+.22*weave;
        rough+=.11*weave;
    }
    // Wind-scoured clearcoat and directional tooling marks on metal. Retain
    // a smooth highlight on the plastic and break it up on sanded hardware.
    speckle+=.23*mill*polish;
    vec3 clay=vec3(.335,.203,.101)*(1.+.22*fleck+.17*fines);
    base=team_ink(base,pos);
    float flake=0.;
    if(paint){
        // Dark and saturated coats carry aluminium flake. Ivory stays solid.
        flake=.62*(1.-smoothstep(.12,.45,min(base.r,min(base.g,base.b))));
        base=pigment_flop(base,normalize(NORMAL),VIEW,.35)*(1.+.42*flake);
    }
	vec3 surface=mix(base*speckle,clay,dust);
    float abrasion=clamp(abs(scrub.x)*11.+scrub.y,0.,1.);
    surface*=1.+abrasion*.22*smoothstep(.76,.91,radius);
    if(tire && !rubber && !relief){
        surface=mix(surface,vec3(.2,.146,.084),.122*grit_mask);
        surface*=.75+.19*fleck;
    }
    float metallic=max(metal,flake)*(1.-dust);
    // Polished metal and glass stay polished between the grains of dust.
    float smoothness=1.-(.34*polish+.52*(1.-metal)*smoothstep(.78,.9,gloss));
    float polished=clamp(rough*smoothness+(.069*fines+.074*fleck)*(paint?.4:.8)+.18*mill*polish+dust*.48,.045,.965);
    float shine=rubber ? .31 : .42;
    // The road wipes the crowns of the tread as soon as the mud sets.
    if(rubber)g.mud*=1.-(1.-.6*g.fresh)*smoothstep(.93,.99,radius);
    g.mud*=1.-min(1.,lamp);
    soak(g,fabric || relief ? 1. : rubber ? .8 : dust,surface,polished,metallic,shine);
    ALBEDO=surface*(.22+.78*cavity*cavity);
    METALLIC=metallic;
    ROUGHNESS=polished;
    SPECULAR=shine;
    AO=cavity;
    // A shallow height derivative avoids requiring authored tangents on each
    // generated fastener. The map is filtered at grazing angles and at range.
    float height=(fleck+.49*fines)*((paint?.000009:.000043)+(rubber?.00012:0.)+.00008*dust)
                  +polish*mill*.000023;
    vec3 du=dFdx(VERTEX), dv=dFdy(VERTEX);
    vec3 u=cross(dv,NORMAL), v=cross(NORMAL,du);
    float det=dot(du,u);
    vec3 slope=sign(det)*(dFdx(height)*u+dFdy(height)*v)/max(abs(det),1e-8);
    vec3 smooth_face=normalize(NORMAL);
    float edge=outline(smooth_face);
    NORMAL=inside_outline(raised(normalize(NORMAL-clamp(slope,vec3(-.22),vec3(.22))),VERTEX,g.height),VIEW,edge);
    // Reflected ribbing behind the lens stays visible when the lights are on.
    float pitch=(pos.x+pos.y*.3)*495.;
    float lens=1.-(.18+.17*cos(pitch))*(1.-smoothstep(.67,3.,fwidth(pitch)));
    EMISSION=lamp*finish.rgb*lens;
    CLEARCOAT=max(paint ? 1.-.86*dust : .018*(1.-dust),rubber ? 0. : g.wet)*(1.-max(g.mud,g.film))*film_outline(smooth_face,VIEW,edge);
    CLEARCOAT_ROUGHNESS=paint ? film_roughness(dust,scuff) : clamp(.23+.046*fleck+.47*dust,.16,.87);
    ALBEDO*=open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
}
