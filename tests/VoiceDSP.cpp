#include "../voice/Rate.hpp"
#include <cassert>
#include <cstdint>
#include <iostream>
#include <limits>
#include <random>

namespace {
using Samples=std::vector<float>;
constexpr int rate=PAW_VOICE_RATE, bytes=PAW_VOICE_MAX_BYTES;
constexpr double tau=6.283185307179586;
std::vector<uint8_t> wav(bytes*PAW_VOICE_CHOICES);
int lengths[PAW_VOICE_CHOICES], offsets[PAW_VOICE_CHOICES];

int prepare(const Samples& data,int channels=1,int capacity=int(wav.size())) {
    int n=pawVoicePrepare(data.data(),int(data.size())/channels,channels,
                         wav.data(),capacity,lengths,offsets);
    assert(n>=0 && n<=PAW_VOICE_CHOICES);
    for(int i=0;i<n;++i) {
        auto p=wav.data()+i*bytes;
        assert(pawVoiceValid(p,lengths[i]));
        assert(2*(offsets[i]+(lengths[i]-44)/2)<=int(data.size()/channels)*2);
        assert(!p[44] && !p[45] && !p[lengths[i]-2] && !p[lengths[i]-1]);
        for(int j=44;j<lengths[i];j+=2)
            assert(std::abs(int(int16_t(p[j] | (p[j+1]<<8))))<=25559);
    }
    return n;
}
Samples tone(int count,double hz,double amplitude=0.1,int sampleRate=rate) {
    Samples signal(count);
    for(int i=0;i<count;i++)signal[i]=float(amplitude*std::sin(tau*hz*i/sampleRate));
    return signal;
}
double rms(const Samples& v) {
    double power=0;
    for(auto x:v)power+=x*x;
    return std::sqrt(power/v.size());
}
}

int main(){
    Samples quiet(rate*3,0);
    assert(!prepare(quiet) && !prepare(Samples(rate,.25f)));
    quiet[120]=1;
    assert(!prepare(quiet));
    assert(!prepare(tone(rate/25,620)) && !prepare(tone(rate*3,60)));
    std::mt19937 rng(947);
    std::normal_distribution<float> noise(0,.003f);
    Samples hiss(rate*3);
    for(auto& x:hiss)x=noise(rng);
    assert(!prepare(hiss));

    auto call=tone(rate/2,623,.012);
    Samples sample(3*rate,0);
    std::copy(call.begin(),call.end(),sample.begin()+rate);
    assert(prepare(sample)==1 && std::abs(offsets[0]-rate)<rate/12);
    const auto clean=std::vector<uint8_t>(wav.begin(),wav.begin()+lengths[0]);
    Samples inverted;
    for(auto x:sample) {inverted.push_back(x);inverted.push_back(-x);}
    assert(prepare(inverted,2)==1 && std::equal(clean.begin(),clean.end(),wav.begin()));
    for(int i=0;i<rate/14;++i)sample[i]=noise(rng)*120;
    assert(prepare(sample)>0 && offsets[0]>rate*9/10);
    for(size_t i=0;i<sample.size();++i)sample[i]+=hiss[i];
    assert(prepare(sample)>0 && offsets[0]>rate*9/10);
    sample[rate]=std::numeric_limits<float>::infinity();
    assert(!prepare(sample));
    auto longCall=tone(rate*5,330,.8);
    assert(prepare(longCall)==1 && lengths[0]<=bytes);
    std::fill(wav.begin()+44,wav.begin()+lengths[0],0);
    assert(!pawVoiceValid(wav.data(),lengths[0]));

    Samples full(PAW_VOICE_MAX_FRAMES);
    for(int i=0;i<4;++i)std::copy(call.begin(),call.end(),full.end()-(2+i)*rate);
    assert(prepare(full)==3 && prepare(full,1,bytes)==1 && prepare(full,1,bytes-1)==0);
    full.push_back(0);
    assert(!prepare(full));

    for(int hz:{8000,16000,22050,24000,44100,48000,96000,192000}) {
        auto output=paws::voiceResample(tone(hz/2,440,.2,hz),hz,1);
        assert(output.size()==rate/2 && std::abs(rms(output)-.14142)<.002);
        if(hz>32000)assert(rms(paws::voiceResample(tone(hz/2,16000,.2,hz),hz,1))<.003);
    }
    assert(paws::voiceResample({},8000,2).empty());
    assert(paws::voiceResample({1,2,3},44100,2).empty());
    std::cout<<"Voice DSP OK: transients, hum, hiss, phase, gain, fades, bounds, 8-192 kHz conversion\n";
}
