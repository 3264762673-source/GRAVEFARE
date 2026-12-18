// Portable offline bake for the five station floors. No runtime ray tests.
// Project the static triangle soup along cosine-distributed directions.
// Each projected fragment stores only the nearest surface above the floor.
// Average the distance-weighted visibility in a fixed order for repeatability.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <limits>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
constexpr float kLimit = 4.4f;
constexpr float kLift = .018f;
constexpr int kDirections = 192;
constexpr double kGolden = 2.39996322972865332;

struct V {
    float x, y, z;
    V operator-(V b) const { return {x-b.x, y-b.y, z-b.z}; }
    V operator+(V b) const { return {x+b.x, y+b.y, z+b.z}; }
    V operator*(float v) const { return {x*v, y*v, z*v}; }
};
using Face = std::array<V,3>;
using Poly = std::array<V,8>;
struct Header {
    int32_t station, x0, z0, width, depth, density;
};
static_assert(sizeof(Header) == 24 && sizeof(Face) == 36, "Requires 32-bit floats and integers");

int clip(const Poly& vertices, int count, Poly& out, float plane, bool above) {
    if (!count) return 0;
    int size=0;
    V a=vertices[count-1];
    bool before = above ? a.y>=plane : a.y<=plane;
    for (int i=0;i<count;++i) {
        const V b=vertices[i];
        const bool keep=above ? b.y>=plane : b.y<=plane;
        if (keep!=before) {
            V point=a+(b-a)*((plane-a.y)/(b.y-a.y));
            point.y=plane;
            out[size++]=point;
        }
        if (keep) out[size++]=b;
        a=b;
        before=keep;
    }
    return size;
}

class Floor {
    Header header;
    int w, d;
    std::vector<Face> geometry;
    std::vector<float> distance, shade;

    void project(const Face& tri, float x, float z, float inv_y, int start, int end) {
        const float scale=static_cast<float>(header.density);
        auto flatten=[=](V a) -> V {
            return {(a.x-a.y*x)*scale-.5f, a.y*inv_y, (a.z-a.y*z)*scale-.5f};
        };
        const V a=flatten(tri[0]), b=flatten(tri[1]), c=flatten(tri[2]);
        const V p=b-a, q=c-a;
        const float det=p.x*q.z-p.z*q.x;
        if (std::abs(det)<1e-7f) return;
        // Advance barycentric coordinates over a conservative pixel box.
        const int l=std::max(0, int(std::ceil(std::min(a.x,std::min(b.x,c.x)))));
        const int r=std::min(w-1, int(std::floor(std::max(a.x,std::max(b.x,c.x)))));
        if(l>r) return;
        const int top=std::max(start,int(std::ceil(std::min(a.z,std::min(b.z,c.z)))));
        const int bottom=std::min(end-1,int(std::floor(std::max(a.z,std::max(b.z,c.z)))));
        if(top>bottom) return;
        const float inv=1.f/det;
        const float udx=q.z*inv, udz=-q.x*inv, vdx=-p.z*inv, vdz=p.x*inv;
        for(int row=top;row<=bottom;++row) {
            // Intersect the row against the three half-planes before sampling.
            const float u0=(row-a.z)*udz;
            const float v0=(row-a.z)*vdz;
            float left=float(l),right=float(r);
            auto trim=[&](float base,float slope) {
                if(slope>0) left=std::max(left,a.x+(-.000005f-base)/slope);
                else if(slope<0) right=std::min(right,a.x+(-.000005f-base)/slope);
                else if(base<-.000005f) left=float(r+1);
            };
            trim(u0,udx);
            trim(v0,vdx);
            trim(1.f-u0-v0,-udx-vdx);
            if (left>right) continue;
            const int lo=int(std::ceil(left)), hi=int(std::floor(right));
            const float dy=p.y*udx+q.y*vdx;
            const float y0=a.y+p.y*u0+q.y*v0;
            float* values=distance.data()+row*w;
            for(int col=lo;col<=hi;++col) {
                const float hit=std::max(.0f,y0+(col-a.x)*dy);
                values[col]=std::min(values[col],hit);
            }
        }
    }

    void sample(const std::vector<Face>& source, float y, int start, int end) {
        geometry.clear();
        for(const Face& input:source) {
            Poly a{}, b{};
            int n=0;
            for(V v:input) a[n++]=v-V{float(header.x0), y+kLift, float(header.z0)};
            n=clip(a,n,b,0.f,true);
            n=clip(b,n,a,kLimit,false);
            for(int j=2;j<n;++j) geometry.push_back({a[0],a[j-1],a[j]});
        }
        for(int i=0;i<kDirections;++i) {
            const float elev=(i+.5f)/kDirections;
            const float inv_y=1.f/std::sqrt(1.f-elev);
            const float tangent=std::sqrt(elev)*inv_y;
            const float x=tangent*float(std::cos(i*kGolden)), z=tangent*float(std::sin(i*kGolden));
            std::fill(distance.begin()+start*w,distance.begin()+end*w,kLimit);
            for(const Face& face:geometry) project(face,x,z,inv_y,start,end);
            for(int j=start*w;j<end*w;++j) {
                const float meters=distance[j];
                const float open=1.f-meters/kLimit;
                shade[j]+=open*open*(.60f+.40f/(1.f+6.0f*meters));
            }
        }
    }

public:
    explicit Floor(const Header& info):header(info),w(info.width*info.density),d(info.depth*info.density),
        distance(w*d,kLimit),shade(w*d,0.f) {}
    void bake(const std::vector<Face>& faces, std::ostream& output) {
        // The lift pit and the street are disjoint in plan. Leave a seam
        // inside the abutment, away from either walkable surface.
        if(header.station==4) {
            const int wall=(12-header.z0)*header.density;
            sample(faces,-5.f,0,wall);
            sample(faces,0.f,wall,d);
        } else sample(faces,0.f,0,d);
        std::array<int,11> histogram{};
        for(float light:shade) {
            const float coverage=std::clamp(light/kDirections,0.f,1.f);
            histogram[size_t(coverage*10.f)]++;
            output.put(static_cast<char>(std::lround(coverage*255.f)));
        }
        if(!output) throw std::runtime_error("Cannot write samples");
        std::cout<<"floor "<<header.station<<" "<<w<<"x"<<d<<" triangles="<<faces.size()<<" deciles=";
        for(int k:histogram) std::cout<<k<<' ';
        std::cout<<'\n';
    }
};
}

int main(int argc,char**argv) {
    if(argc!=3) {std::cerr<<"usage: bounce geometry.tri light.r8\n";return 2;}
    std::ifstream in(argv[1],std::ios::binary|std::ios::ate);
    if (!in) return 2;
    const auto size=static_cast<std::streamoff>(in.tellg());
    if(size<60||size>268435456||(size-24)%36!=0) return 2;
    in.seekg(0);
    Header h{};
    in.read(reinterpret_cast<char*>(&h),sizeof h);
    if(h.station<1||h.station>5||h.density<1||h.density>24||h.width<1||h.width>160||
       h.depth<1||h.depth>160||h.x0 < -200||h.x0>200||h.z0 < -200||h.z0>200) return 2;
    std::vector<Face> faces((size-24)/36);
    in.read(reinterpret_cast<char*>(faces.data()),size-24);
    if(!in) return 2;
    for(const Face& face:faces) for(V v:face)
        if(!(std::abs(v.x)<1e4f&&std::abs(v.y)<1e4f&&std::abs(v.z)<1e4f)) return 2;
    std::ofstream out(argv[2],std::ios::binary);
    if(!out) return 2;
    Floor floor(h);
    floor.bake(faces,out);
    return 0;
}
