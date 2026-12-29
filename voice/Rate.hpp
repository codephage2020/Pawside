#pragma once
#include "Voice.h"
#include <algorithm>
#include <cmath>
#include <vector>

namespace paws {
// Media Foundation can deliver a decoder's native sample rate. Use a
// phase table so high-frequency content won't fold into the pet's voice
// when converting phone or studio recordings to the shared 24 kHz format.
inline std::vector<float> voiceResample(const std::vector<float>& input, int hz, int channels) {
    if (hz<8000 || hz>192000 || channels<1 || channels>2 ||
        input.size()%channels || input.size()>size_t(hz)*channels*PAW_VOICE_INPUT_SECONDS) return {};
    if (hz==PAW_VOICE_RATE) return input;
    int frames=int(input.size()/channels);
    const double ratio=double(hz)/PAW_VOICE_RATE;
    const double cutoff=std::min(1.,1./ratio)*.94;
    const int radius=int(std::ceil(12/cutoff)), width=2*radius, phases=256;
    const double pi=3.141592653589793;
    std::vector<float> kernel(phases*width);
    for (int phase=0;phase<phases;++phase) {
        double sum=0;
        float* row=kernel.data()+phase*width;
        for (int j=0;j<width;++j) {
            double t=(j+1-radius)-double(phase)/phases;
            double x=pi*t*cutoff;
            row[j]=float((x==0 ? 1 : std::sin(x)/x) * (.5+.5*std::cos(pi*t/radius)));
            sum+=row[j];
        }
        for (int j=0;j<width;++j) row[j]/=float(sum);
    }
    int count=int(std::round(frames/ratio));
    std::vector<float> result(count*channels);
    for (int i=0;i<count;++i) {
        double pos=i*ratio;
        int start=int(pos)-radius+1;
        const float* row=kernel.data()+int((pos-int(pos))*phases)*width;
        for (int c=0;c<channels;++c) {
            float value=0;
            for (int k=0;k<width;++k)
                value+=input[std::clamp(start+k,0,frames-1)*channels+c]*row[k];
            result[i*channels+c]=value;
        }
    }
    return result;
}
}
