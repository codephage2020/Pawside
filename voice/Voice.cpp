#include "Voice.h"
#include <algorithm>
#include <array>
#include <cmath>
#include <complex>
#include <cstring>
#include <vector>

namespace {
using std::min;
using std::max;
using Samples = std::vector<float>;
constexpr int rate = PAW_VOICE_RATE, step = rate/100; // 10 ms
constexpr int maxSteps = (PAW_VOICE_MAX_BYTES - 44) / (2*step);
constexpr int lead = 4, tail = 8;
constexpr double pi = 3.141592653589793;

// An inverted stereo channel can completely cancel a close-miked voice.
// Use the stronger channel in that case. Otherwise average to reduce noise.
Samples cleanInput(const float *pcm, int frames, int channels) {
    double left = 0, right = 0, cross = 0;
    for (int i=0; i<frames; ++i) {
        const float *p = pcm + i*channels;
        if (!std::isfinite(p[0]) || !std::isfinite(p[channels-1])) return {};
        double a = p[0], b = p[channels-1];
        left += a*a; right += b*b; cross += a*b;
    }
    bool single = channels == 1 || cross < -.2*std::sqrt(left*right)
                  || min(left,right) < .01*max(left,right);
    int side = right > left ? 1 : 0;
    Samples mono(frames);
    for (int i=0; i<frames; ++i) {
        const float *p = pcm+i*channels;
        double x = single ? p[side] : (double(p[0])+p[1])*.5;
        mono[i] = float(std::clamp(x,-2.,2.));
    }
    // Forward/backward Butterworth high-pass removes rumble with no
    // phase shift. Initialize each pass at the nearest boundary to avoid
    // turning a constant DC offset into an artificial transient.
    double k = std::tan(pi*75/rate), norm = 1/(1+std::sqrt(2.)*k+k*k);
    double a1 = 2*(k*k-1)*norm, a2 = (1-std::sqrt(2.)*k+k*k)*norm;
    for (int direction : {1,-1}) {
        int start = direction==1 ? 0 : frames-1;
        double x1=mono[start],x2=x1,y1=0,y2=0;
        for (int i=start;i>=0 && i<frames;i+=direction) {
            double x=mono[i], y=(x-2*x1+x2)*norm-a1*y1-a2*y2;
            x2=x1; x1=x; y2=y1; y1=y;
            mono[i]=float(y);
        }
    }
    return mono;
}

Samples envelope(const Samples& samples) {
    Samples levels;
    for (int i=0; i<int(samples.size()); i+=step) {
        double power=0;
        for (int j=i; j<min(i+step,int(samples.size())); ++j)
            power+=samples[j]*samples[j];
        levels.push_back(float(std::sqrt(power/step)));
    }
    return levels;
}

struct Take {int start, end; float score;};
std::vector<Take> findTakes(const Samples& levels, float floor, float loud) {
    // Short gaps belong to the same bark. Score sustained energy, cap
    // isolated peaks, and allow already trimmed, continuously voiced clips.
    float gate = max(.012f*loud, floor < .70f*loud ? 1.35f*floor : .12f*loud);
    const int n=int(levels.size()), width=maxSteps-lead-tail;
    Samples sums(n+1);
    for (int i=0;i<n;++i) {
        float weight = levels[i] < gate ? 0 : min(1.15f, std::sqrt(std::sqrt(levels[i]/loud)));
        sums[i+1]=sums[i]+weight;
    }
    std::vector<Take> takes;
    int first=-1,last=-1,voiced=0;
    for (int i=0;i<=n;++i) {
        if (i<n && levels[i]>=gate) {
            if (first<0) first=i;
            last=i; ++voiced;
        }
        if (first<0 || (i<n && i-last<=18)) continue;
        if (voiced>=5) {
            int start=first, end=min(last+1,first+width);
            // For a long continuous call, prefer a strong window with
            // quiet boundaries over a hard cut through the loudest part.
            float best=-1e9f;
            for (int a=first,b=end;b<=last+1;++a,++b) {
                float rank=sums[b]-sums[a]-3*min(2.f,(levels[a]+levels[b-1])/loud);
                if (rank>best) {start=a;end=b;best=rank;}
            }
            float score=(sums[end]-sums[start])/std::sqrt(16.f+end-start);
            score*=min(1.f,voiced/16.f);
            takes.push_back({max(0,start-lead)*step, min(n,end+tail)*step, score});
        }
        first=-1;voiced=0;
    }
    std::stable_sort(takes.begin(),takes.end(),[](Take a,Take b){return a.score>b.score;});
    return takes;
}

// Skip mains hum and uncorrelated hiss before the loudness stage can
// amplify either one. A pitched whistle has strong lagged correlation
// even when its fundamental is high.
bool hasSignal(const Samples& clip) {
    double energy=0, change=0;
    for (size_t i=1;i<clip.size();++i) {
        double x=clip[i], d=x-clip[i-1];
        energy+=x*x; change+=d*d;
    }
    if (energy==0 || change<.00045*energy) return false;
    if (change<1.5*energy) return true;
    for (int lag=1;lag<=12;++lag) {
        double cross=0;
        for (int i=lag;i<int(clip.size());++i) cross+=clip[i]*clip[i-lag];
        if (std::abs(cross)>.15*energy) return true;
    }
    return false;
}

constexpr int N=512, hop=N/4;
using Spectrum = std::array<std::complex<float>,N>;
void transform(Spectrum& x, bool inverse) {
    for (int i=1,j=0;i<N;++i) {
        int bit=N/2;
        while (j&bit) {j^=bit;bit>>=1;}
        j^=bit;
        if (i<j) std::swap(x[i],x[j]);
    }
    for (int size=2;size<=N;size*=2) {
        auto w=std::polar(1.f,float((inverse?2:-2)*pi/size));
        for (int i=0;i<N;i+=size) {
            std::complex<float> phase=1;
            for (int j=i;j<i+size/2;++j) {
                auto delta=phase*x[j+size/2];
                x[j+size/2]=x[j]-delta; x[j]+=delta;
                phase*=w;
            }
        }
    }
}

// Estimate the stationary background from quiet parts of the recording.
// Time/frequency smoothing and a gain floor preserve breath and soft tails.
void suppressNoise(Samples& clip, const Samples& input, const Samples& levels, float floor) {
    std::array<float,N> window{},noise{},gain{},power{};
    for (int i=0;i<N;++i) window[i]=float(std::sin(pi*(i+.5)/N));
    Spectrum bins;
    auto analyze=[&](const Samples& data,int pos) {
        for (int i=0;i<N;++i)
            bins[i]=(i+pos>=0 && i+pos<int(data.size())) ? data[i+pos]*window[i] : 0;
        transform(bins,false);
    };
    int count=0;
    int stride=max(1,int(levels.size())/300);
    for (int i=0;i+2<int(levels.size());i+=stride) {
        if (max({levels[i],levels[i+1],levels[i+2]})>floor*1.6f) continue;
        analyze(input,i*step);
        for (int j=0;j<N;++j) noise[j]+=std::norm(bins[j]);
        ++count;
    }
    if (count<3) return;
    for (float& f : noise) f/=count;
    gain.fill(1);
    Samples mix(clip.size(),0);
    for (int pos=-N+hop;pos<int(clip.size());pos+=hop) {
        analyze(clip,pos);
        for (int j=0;j<N;++j) power[j]=std::norm(bins[j]);
        for (int j=0;j<N;++j) {
            auto smooth=[j](const std::array<float,N>& x) {
                return x[(j+N-1)%N]+2*x[j]+x[(j+1)%N];
            };
            float ratio = 1.45f*smooth(noise)/(smooth(power)+1e-12f);
            float desired = std::sqrt(max(.04f,1-ratio));
            gain[j]+=(desired-gain[j])*(desired>gain[j] ? .85f:.28f);
            bins[j]*=gain[j];
        }
        transform(bins,true);
        // Four half-sine windows overlap, their squares sum to two.
        for (int i=max(0,-pos);i<min(N,int(mix.size())-pos);++i)
            mix[i+pos]+=bins[i].real()*window[i]/(2*N);
    }
    clip.swap(mix);
}

void put(uint8_t *p, uint32_t value, int bytes=4) {
    for (int i=0;i<bytes;++i) {p[i]=uint8_t(value);value>>=8;}
}
void header(uint8_t *out,int size) {
    std::memcpy(out,"RIFF",4);put(out+4,size-8);
    std::memcpy(out+8,"WAVEfmt ",8);put(out+16,16);put(out+20,1,2);put(out+22,1,2);
    put(out+24,rate);put(out+28,rate*2);put(out+32,2,2);put(out+34,16,2);
    std::memcpy(out+36,"data",4);put(out+40,size-44);
}
int encode(const Samples& clip,uint8_t *out) {
    auto levels=envelope(clip);
    std::sort(levels.begin(),levels.end());
    float reference=levels[levels.size()-min<size_t>(5,levels.size()/4+1)];
    if (reference<.00015f) return 0;
    double energy=0;
    int active=0;
    for (float level:levels) if (level>.12f*reference) {
        double value=min(level,reference*1.5f);
        energy+=value*value;
        ++active;
    }
    // Match active loudness instead of normalizing to a single peak.
    double volume=min(160.,.083/std::sqrt(energy/active));
    int count=int(clip.size()), size=44+2*count;
    header(out,size);
    for (int i=0;i<count;++i) {
        double x=clip[i]*volume;
        if (std::abs(x)>.55)
            x=std::copysign(.55+.23*std::tanh((std::abs(x)-.55)/.23),x);
        double fade=min({1.,double(i)/(.006*rate),double(count-1-i)/(.032*rate)});
        x*=fade*fade*(3-2*fade);
        put(out+44+2*i,uint16_t(std::lround(32767*x)),2);
    }
    return size;
}
}

int pawVoiceValid(const uint8_t *wav, int size) {
    if (!wav || size<44+10*step || size>PAW_VOICE_MAX_BYTES || size%2) return 0;
    uint8_t expected[44];
    header(expected,size);
    return std::memcmp(wav,expected,44)==0 &&
        std::any_of(wav+44,wav+size,[](uint8_t sample){return sample!=0;});
}

int pawVoicePrepare(const float *pcm,int frames,int channels,uint8_t *output,
                    int capacity,int *lengths,int *offsets) {
    if (!pcm || !output || !lengths || !offsets || capacity<PAW_VOICE_MAX_BYTES ||
        frames<5*step || frames>PAW_VOICE_MAX_FRAMES || (channels!=1 && channels!=2)) return 0;
    auto input=cleanInput(pcm,frames,channels);
    if (input.empty()) return 0;
    auto levels=envelope(input),sorted=levels;
    std::sort(sorted.begin(),sorted.end());
    float loud=sorted[sorted.size()-5], floor=sorted[sorted.size()/5];
    if (loud<.00025f) return 0;
    int count=0;
    for (const auto& take : findTakes(levels,floor,loud)) {
        Samples clip(input.begin()+take.start,input.begin()+min(frames,take.end));
        if (!hasSignal(clip)) continue;
        if (floor>loud*.001f && floor<loud*.70f) suppressNoise(clip,input,levels,floor);
        int size=encode(clip,output+count*PAW_VOICE_MAX_BYTES);
        if (!size) continue;
        offsets[count]=take.start;
        lengths[count++]=size;
        if (count>=PAW_VOICE_CHOICES || (count+1)*PAW_VOICE_MAX_BYTES>capacity) break;
    }
    return count;
}
