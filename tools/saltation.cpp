// Wind-ripple reference field. x is crosswind, y is downwind. Rebuild with
// c++ -O3 -std=c++17 tools/saltation.cpp -o build/saltation
// build/saltation | ffmpeg -v error -f rawvideo -pixel_format rgba -video_size 1024x1024 -i - -frames:v 1 -y assets/sand/ripples.png
// One texel is one centimetre. No baked light or albedo. The bed shader
// bends and erodes the small forms differently for each seed and track.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>

namespace {
constexpr int side = 1024;
using Field = float[side][side];
Field bed, change, hop, shear, flurry;
using Pixel = std::array<unsigned char, 4>;
Pixel result[side][side];
int wrap(int a) { return a & (side-1); }
float hash(int i,int j) {
    uint32_t a = (uint32_t(i)*2891336453U) ^ (uint32_t(j)*747796405U) ^ 120919U;
    a = ((a>>16)^a)*2246822519U;
    a = ((a>>13)^a)*3266489917U;
    return float((a>>16)^a)*(2.f/4294967296.f)-1.f;
}
float mix(float a,float b,float t){return a+t*(b-a);}
float curve(float t){return t*t*(3.f-2.f*t);}
float gust(int x,int y,int scale) {
    int i=x/scale,j=y/scale,m=side/scale;
    float u=curve(float(x%scale)/scale), v=curve(float(y%scale)/scale);
    int r=(i+1)%m, s=(j+1)%m;
    return mix(mix(hash(i,j),hash(r,j),u),mix(hash(i,s),hash(r,s),u),v);
}
void start(){
    for(int y=0;y<side;y++) for(int x=0;x<side;x++){
        bed[y][x]=.015f*hash(x,y)+.021f*gust(x,y,8);
        hop[y][x]=5.36f+2.24f*gust(x,y,128)+.72f*gust(x,y,32);
        shear[y][x]=1.32f*gust(wrap(x+375),y,256)+.56f*gust(x,y,64);
        flurry[y][x]=.315f+.126f*gust(wrap(x+129),y,128)+.087f*gust(x,y,64);
    }
}
void step(int k) {
    // Incoming saltating grains hit a windward slope more often than a
    // sheltered face. Send the excess splash to four downwind neighbours.
    // Signed flux is the perturbation around uniform background transport.
    float direction=.46f*std::sin(k*.084f)+.28f*std::sin(k*.047f);
    for(int y=0;y<side;y++) for(int x=0;x<side;x++){
        float h=bed[y][x];
        float pitch=(bed[wrap(y+1)][x]-bed[wrap(y-1)][x])*.5f;
        // Upwind crests intercept incoming splash and starve the lee.
        float shadow=std::max(bed[wrap(y-5)][x]-h,.42f*(bed[wrap(y-14)][x]-h));
        float exposed=1.f-.79f*std::clamp(shadow*.86f,0.f,1.f);
        float q=flurry[y][x]*std::clamp(pitch,-.055f,.128f)*exposed;
        float run=hop[y][x]+.52f*std::clamp(h,-1.f,1.f);
        float across=3.f+direction+shear[y][x];
        int a=int(across), b=int(run);
        float u=across-a,v=run-b;
        int l=wrap(x+a-3),r=wrap(l+1),p=wrap(y+b),s=wrap(p+1);
        change[y][x]-=q;
        change[p][l]+=q*(1.f-v)*(1.f-u);
        change[p][r]+=q*(1.f-v)*u;
        change[s][l]+=q*v*(1.f-u);
        change[s][r]+=q*v*u;
        // Diffusive creep and slope failure. Each face is visited once.
        float dx=h-bed[y][wrap(x+1)],dy=h-bed[wrap(y+1)][x];
        float tx=.198f*dx+.088f*(dx-std::clamp(dx,-.59f,.59f));
        float ty=.103f*dy+.181f*(dy-std::clamp(dy,-.59f,.59f));
        change[y][x]-=tx+ty;
        change[y][wrap(x+1)]+=tx;
        change[wrap(y+1)][x]+=ty;
    }
    for(int y=0;y<side;y++) for(int x=0;x<side;x++){
        bed[y][x]+=change[y][x];
        change[y][x]=0.f;
    }
}
unsigned char encode(float a) {
    return static_cast<unsigned char>(std::clamp(a*255.f+.5f,0.f,255.f));
}
} // namespace
int main(){
    start();
    for(int k=0;k<104;k++) step(k);
    double sum=0.,rms=0.;
    for(int y=0;y<side;y++) for(int x=0;x<side;x++){
        float h=bed[y][x];
        sum+=h;
        rms+=h*h;
        float dx=(bed[y][wrap(x-1)]-bed[y][wrap(x+1)])*.5f;
        float dy=(bed[wrap(y-1)][x]-bed[wrap(y+1)][x])*.5f;
        float shelter=0.f;
        for(int d: {2,4,8,13}){
            float hill=std::max(bed[wrap(y-d)][x],bed[wrap(y+d)][x]);
            shelter=std::max(shelter,(hill-h)/float(d));
        }
        result[y][x]={encode(.5f+dx*1.2f),encode(.5f+dy*.87f),encode(.5f+h/6.f),encode(1.f-shelter)};
    }
    std::fprintf(stderr,"Mean height %.4f cm, RMS %.4f cm\n",sum/(side*side),std::sqrt(rms/(side*side)));
    return std::fwrite(result,1,sizeof(result),stdout)==sizeof(result) ? 0 : 1;
}
