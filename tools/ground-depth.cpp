// Downsample the existing calibrated height planes into contact-scale banks.
// From the root run c++ -std=c++17 -O3 tools/ground-depth.cpp -o build/depth/bake
// and build/depth/bake. FFmpeg only unpacks the lossless RGBA data.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <vector>

using Byte = std::uint8_t;
using Grid = std::vector<double>;
constexpr int N=256, src=2048, step=src/N;
constexpr double unit=.000375; // metres per byte above/below 128

// Wrapped Gaussian at the effective contact radius. A tire follows a stone
// cluster or a broad crack, rather than the sub-millimetre faces inside it.
Grid blur(Grid h,double radius){
    const int cut=int(std::ceil(3.*radius));
    Grid weights(2*cut+1), tmp(N*N);
    double total=0.;
    for(int i=-cut;i<=cut;++i)total+=(weights[cut+i]=std::exp(-.5*i*i/(radius*radius)));
    for(double &w:weights)w/=total;
    for(int pass=0;pass<2;++pass){
        for(int j=0;j<N;++j)for(int i=0;i<N;++i){
            double sum=0;
            for(int k=-cut;k<=cut;++k)sum+=weights[cut+k]*h[j*N+((i+k+N)%N)];
            tmp[i*N+j]=sum;
        }
        std::swap(h,tmp);
    }
    return h;
}
int main(){
    FILE *reader=popen("ffmpeg -v error -i assets/ground/relief.png -vf crop=2048:8192:0:0 "
                       "-f rawvideo -pix_fmt rgba -","r");
    if(!reader)return 1;
    std::vector<Byte> source(src*src*4), table(N*N*4);
    // Original width, contact radius, maximum clast relief. Layers match strata.
    struct Bed { double metres, radius, amplitude; };
    const Bed beds[]={{3.,.039,.028},{1.5,.038,.034},{1.5,.028,.022},{2.,.041,.043}};
    for(int layer=0;layer<4;++layer){
        if(fread(source.data(),1,source.size(),reader)!=source.size())return 2;
        Grid h(N*N);
        const auto &b=beds[layer];
        for(int j=0;j<src;++j)for(int i=0;i<src;++i)
            h[j/step*N+i/step]+=double(source[4*(j*src+i)+2])/(step*step);
        h=blur(h,b.radius*N/b.metres);
        double mean=0, variance=0;
        for(double v:h)mean+=v/h.size();
        for(double v:h)variance+=(v-mean)*(v-mean)/h.size();
        if(variance<.01)return 3;
        for(double &v:h)v=b.amplitude*std::tanh((v-mean)/std::sqrt(variance)*.58);
        // Loose material slumps down the steepest edges. Move height between
        // neighbours, including across the repeating boundary. Preserve mean.
        const double limit=.49*b.metres/N;
        for(int pass=0;pass<48;++pass){
            for(int j=0;j<N;++j)for(int i=0;i<N;++i){
                int k=j*N+i;
                for(int t:{j*N+(i+1)%N,((j+1)%N)*N+i}){
                    double excess=h[k]-h[t];
                    double move=.49*(excess-std::clamp(excess,-limit,limit));
                    h[k]-=move; h[t]+=move;
                }
            }
        }
        mean=0;
        for(double v:h)mean+=v/h.size();
        for(int i=0;i<N*N;++i)
            table[4*i+layer]=Byte(std::clamp(128.+std::round((h[i]-mean)/unit),0.,255.));
        const auto range=std::minmax_element(h.begin(),h.end());
        printf("channel %d, %5.1f to %5.1f mm\n",layer,1000*(*range.first-mean),1000*(*range.second-mean));
    }
    if(pclose(reader))return 4;
    FILE *writer=fopen("assets/sand/contact.bin","wb");
    if(!writer || fwrite(table.data(),1,table.size(),writer)!=table.size())return 5;
    return fclose(writer);
}
