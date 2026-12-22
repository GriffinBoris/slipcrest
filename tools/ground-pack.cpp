// Offline only. Build from the project root after tools/ground-sources.py.
// c++ -std=c++17 -O3 tools/ground-pack.cpp -o build/ground/pack && build/ground/pack
// Each vertical slice imports separately. Godot builds a mip chain per layer.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <stdexcept>
#include <string>
#include <vector>

using Byte = std::uint8_t;
using Buffer = std::vector<Byte>;
using Grid = std::vector<float>;
constexpr int size = 2048, pixels = size * size;
struct Scan {
    const char *file;
    float normal_gain, span;
};
constexpr Scan scans[] = {
    {"gravel_ground_01", 1.24f, 97.f},
    {"red_dirt_mud_01", 1.f, 90.f},
    {"mud_cracked_dry_03", 1.f, 136.f},
    {"terrain_red_01", .91f, 145.f},
    {"rock_face_03", 1.f, 120.f}
};

Buffer read_map(const Scan &scan, const char *channel, bool rgb = false) {
    const auto name = std::string(scan.file) + "-" + channel + ".jpg";
    auto cmd = "ffmpeg -v error -i build/ground/refs/" + name +
               " -f rawvideo -pix_fmt " + (rgb ? "rgb24" : "gray") + " -";
    Buffer buf(pixels * (rgb ? 3 : 1));
    auto *pipe = popen(cmd.c_str(), "r");
    if (!pipe) throw std::runtime_error(name);
    bool valid = fread(buf.data(), 1, buf.size(), pipe) == buf.size() && fgetc(pipe) == EOF;
    if (pclose(pipe) || !valid) throw std::runtime_error("Expected a 2K square " + name);
    return buf;
}

// Wrapped low pass. Remove broad lighting and tilt without making a seam
// at any edge of the scan. The actual world supplies broad colour and grade.
Grid blur(Grid src, int radius) {
    Grid tmp(pixels);
    for (int pass=0; pass<2; ++pass) {
        for (int y=0; y<size; ++y) {
            auto at = [&](int x) { return src[y*size + ((x+size)%size)]; };
            double sum = 0.;
            for (int x=-radius; x<=radius; ++x) sum += at(x);
            for (int x=0; x<size; ++x) {
                tmp[x*size+y] = float(sum / (2*radius+1));
                sum += at(x+radius+1) - at(x-radius);
            }
        }
        std::swap(tmp,src);
    }
    return src;
}
Byte pack(float value) {
    return static_cast<Byte>(std::clamp(value + .5f, 0.f, 255.f));
}
void layer(const Scan &s, bool relief, FILE *out) {
    Buffer slice(4*pixels);
    if (relief) {
        auto normal = read_map(s,"nor_gl",true);
        auto height = read_map(s,"Displacement");
        auto ao = read_map(s,"AO");
        auto mid = blur(Grid(height.begin(),height.end()),96);
        // Several JPEG normal sources have non-neutral channel midpoints.
        // Remove the DC tilt before decoding the signed tangent components.
        double x=0, y=0, h=0;
        for (int i=0; i<pixels; ++i) {
            x+=normal[3*i]; y+=normal[3*i+1]; h+=height[i];
        }
        for (int i=0; i<pixels; ++i) {
            slice[4*i  ] = pack(127.5f + (normal[3*i  ]-float(x/pixels))*s.normal_gain);
            slice[4*i+1] = pack(127.5f - (normal[3*i+1]-float(y/pixels))*s.normal_gain);
            float local = height[i] - (.78f*mid[i] + .22f*float(h/pixels));
            slice[4*i+2] = pack(127.5f + local * 235.f/s.span);
            slice[4*i+3] = ao[i];
        }
    } else {
        auto albedo = read_map(s,"Diffuse",true);
        auto rough = read_map(s,"Rough");
        Grid luma(pixels);
        double sum=0;
        for (int i=0; i<pixels; ++i) {
            luma[i]=(.27f*albedo[3*i]+.61f*albedo[3*i+1]+.12f*albedo[3*i+2]);
            sum+=luma[i];
        }
        auto mid=blur(std::move(luma),117);
        for (int i=0; i<pixels; ++i) {
            float balance=std::clamp(float(sum/pixels)/std::max(1.f,mid[i]),.74f,1.36f);
            for (int c=0; c<3; ++c)
                slice[4*i+c]=pack(albedo[3*i+c]*(.18f+.82f*balance));
            slice[4*i+3]=rough[i];
        }
    }
    if (fwrite(slice.data(),1,slice.size(),out)!=slice.size()) throw std::runtime_error("encode failed");
}
int main() {
    for (bool relief : {false,true}) {
        auto cmd=std::string("ffmpeg -v error -y -f rawvideo -pixel_format rgba -video_size 2048x10240 "
                             "-i - -frames:v 1 -compression_level 7 assets/ground/") +
                             (relief ? "relief.png" : "aggregate.png");
        auto *out=popen(cmd.c_str(),"w");
        if (!out) return 1;
        for (auto &s:scans) layer(s,relief,out);
        if (pclose(out)) return 1;
    }
}
