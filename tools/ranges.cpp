// Distant basin rim. Bake *directions, depth and coverage*, never lit colours.
// Run from repo root. Only the generated PNG goes into the build.
// c++ -O3 -std=c++17 tools/ranges.cpp -o build/ranges
// build/ranges | ffmpeg -v error -f rawvideo -pixel_format rgba -video_size 8192x384 -i - -frames:v 1 -y assets/sky/ranges.png
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <vector>

namespace {
constexpr int width = 8192, height = 384, rows = 692;
constexpr double turn = 6.283185307179586;
using Pixel = std::array<unsigned char, 4>;
Pixel result[height][width]{};
int seed;

double hash(int x, int y) {
    uint32_t v = (uint32_t(x)*2891336453U) ^ (uint32_t(y)*747796405U) ^ uint32_t(seed);
    v = ((v >> 16) ^ v) * 2246822519U;
    v = ((v >> 13) ^ v) * 3266489917U;
    return ((v >> 16) ^ v) * (2./4294967296.) - 1.;
}

double mix(double a, double b, double t) { return a + (b-a)*t; }
double noise(double x, double y, int n) {
    x *= n;
    y *= n;
    int u = int(floor(x)), v = int(floor(y));
    double a = x - u, b = y - v;
    a = a*a*(3.-2.*a);
    b = b*b*(3.-2.*b);
    u = (u+n*4)%n;
    int r = (u+1)%n;
    return mix(mix(hash(u,v),hash(r,v),a),mix(hash(u,v+1),hash(r,v+1),a),b);
}

// x is azimuth in turns, y radial distance in fractions of a circumference.
// Steep, branching spurs form where neighbouring catchment slopes meet.
double highland(double x, double y) {
    double envelope = .66+.46*noise(x,.772,7)+.34*noise(x,.501,17);
    double u = x + .0023*noise(x, y, 88) + .00033*noise(x,y,327);
    double v = y + .0048*noise(x,.87,22) + .0021*noise(x,y,71);
    double flank = (v-.028)*42.;
    double arch = .069 - .042*std::abs(flank) - .027*flank*flank;
    double rock = .032*noise(u,v,24) + .014*noise(u,v,53);
    double gain = .016;
    double persistence = 1.;
    for (int n=81; n<=5184; n*=2) {
        double fold = std::abs(noise(u,v*.61,n));
        rock += gain*persistence*(.59-fold*1.63);
        persistence = .48+.72*std::min(1.,1.2*fold);
        gain *= .553;
    }
    // Valley floors feather into alluvial fans before the next range.
    return std::max(-.028, envelope*(arch+rock));
}

unsigned char encode(double a) {
    return static_cast<unsigned char>(std::clamp(a*255.+.5,0.,255.));
}

void range(int belt) {
    seed = 98411 + belt*823743;
    std::vector<float> terrain(rows*width);
    auto at = [&](int x, int y) -> float& { return terrain[y*width + (x & (width-1))]; };
    for(int j=0;j<rows;j++) for(int i=0;i<width;i++)
        at(i,j) = float(highland(double(i)/width, double(j)*.062/rows));
    double stride = .92+.91*belt;
    double relief = .78+.52*belt;
    for(int x=0;x<width;x++) {
        int bottom = 0;
        for(int j=1;j<rows-1 && bottom<height;j++) {
            double z = j*.062/rows;
            double depth = stride*(.83+z*turn);
            double h = at(x,j)*relief;
            int top = std::min(height, int((std::atan(h*stride/depth)+.031)*height/.287));
            if (top<=bottom) continue;
            double dx = (at(x-1,j)-at(x+1,j))*(width/(2.*turn))*stride/depth*relief;
            double dz = (at(x,j-1)-at(x,j+1))*(rows/(2.*turn*.062))*relief;
            double inv = .5/std::sqrt(1.+dx*dx+dz*dz);
            for(; bottom<top; bottom++) {
                auto& px = result[height-1-bottom][x];
                if(px[3]) continue;
                px = {encode(.5+dx*inv),encode(.5+dz*inv),encode(depth/3.62),255};
            }
        }
    }
}
} // namespace
int main() {
    for(int i=0;i<3;i++) range(i);
    return std::fwrite(result,1,sizeof(result),stdout)==sizeof(result) ? 0 : 1;
}
