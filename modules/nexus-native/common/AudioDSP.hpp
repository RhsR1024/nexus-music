// Original NexusMusic DSP. No allocation or locks in the render path.
#pragma once
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <complex>
#include <cstdint>
#include <utility>

namespace nexus {
class AudioDSP {
  struct Filter { double b0=1,b1=0,b2=0,a1=0,a2=0; };
  struct Memory { double z1=0,z2=0; };
  static constexpr size_t ringSize=16384, fftSize=2048;
  std::array<float,ringSize> ring{};
  std::atomic<size_t> write{0},read{0};
  std::array<std::atomic<float>,10> gains{};
  std::array<Filter,10> filters{};
  std::array<std::array<Memory,10>,8> memory{};
  std::atomic<bool> enabled{false};
  std::atomic<bool> spectrumActive{true};
  std::atomic<bool> configDirty{true};
  std::atomic<float> manualPreampDB{0};
  std::atomic<double> sampleRate{44100};
  std::array<float,fftSize> history{};
  std::array<float,fftSize> hannWindow{};
  std::array<std::complex<float>,12> fftRoots{};
  std::array<std::pair<size_t,size_t>,32> bandBounds{};
  double cachedBandRate=0;
  size_t historyPosition=0,historyCount=0;
  float preamp=1;
  bool active=false;
  static constexpr double pi=3.14159265358979323846;
  void initTables() {
    for(size_t i=0;i<fftSize;i++) hannWindow[i]=static_cast<float>(.5-.5*std::cos(2*pi*i/(fftSize-1)));
    size_t stage=0;
    for(size_t length=2;length<=fftSize;length<<=1,stage++) {
      fftRoots[stage]=std::polar(1.f,static_cast<float>(-2*pi/length));
    }
  }
  void ensureBandBounds(double rate) {
    if(rate==cachedBandRate) return;
    cachedBandRate=rate;
    const double upper=std::min(20000.,rate/2);
    for(size_t band=0;band<32;band++) {
      const double low=20*std::pow(upper/20,band/32.), high=20*std::pow(upper/20,(band+1)/32.);
      const size_t first=std::max<size_t>(1,static_cast<size_t>(low*fftSize/rate));
      const size_t last=std::min<size_t>(fftSize/2,std::max(first+1,static_cast<size_t>(high*fftSize/rate)));
      bandBounds[band]={first,last};
    }
  }
public:
  AudioDSP() { initTables(); }
  static constexpr std::array<double,10> frequencies={31,62,125,250,500,1000,2000,4000,8000,16000};
  std::atomic<bool> supported{false};
  void prepare(double rate, bool floatingPoint) {
    sampleRate.store(rate>0?rate:44100,std::memory_order_relaxed); supported.store(floatingPoint,std::memory_order_relaxed);
    for(auto& channel:memory) for(auto& state:channel) state={};
    configDirty.store(true,std::memory_order_release);
  }
  void setSpectrumActive(bool on) {
    spectrumActive.store(on,std::memory_order_relaxed);
  }
  bool isProcessingNeeded() const {
    return enabled.load(std::memory_order_relaxed) || spectrumActive.load(std::memory_order_relaxed);
  }
  void configure(bool on, const std::array<float,10>& values, float preampDB=0) {
    manualPreampDB.store(std::isfinite(preampDB)?std::clamp(preampDB,-12.f,12.f):0.f,std::memory_order_relaxed);
    for(size_t i=0;i<10;i++) gains[i].store(std::isfinite(values[i])?std::clamp(values[i],-12.f,12.f):0.f,std::memory_order_relaxed);
    enabled.store(on,std::memory_order_relaxed);
    configDirty.store(true,std::memory_order_release);
  }
  void beginBuffer() {
    active=enabled.load(std::memory_order_relaxed);
    if(!active) return;
    if(!configDirty.exchange(false,std::memory_order_acq_rel)) return;
    double largest=0,rate=sampleRate.load(std::memory_order_relaxed);
    for(size_t i=0;i<10;i++) {
      const double gain=gains[i].load(std::memory_order_relaxed); largest=std::max(largest,gain);
      const double amplitude=std::pow(10.,gain/40.), omega=2*pi*std::min(frequencies[i],rate*.475)/rate;
      const double alpha=std::sin(omega)/2, cosine=std::cos(omega), a0=1+alpha/amplitude;
      filters[i]={(1+alpha*amplitude)/a0, -2*cosine/a0, (1-alpha*amplitude)/a0,
                  -2*cosine/a0, (1-alpha/amplitude)/a0};
    }
    preamp=static_cast<float>(std::pow(10.,(manualPreampDB.load(std::memory_order_relaxed)-1.5*largest)/20.));
  }
  float headroomDB() const {
    float largest=0; for(const auto& gain:gains) largest=std::max(largest,gain.load(std::memory_order_relaxed)); return -1.5f*largest;
  }
  void process(float* const channels[], const uint32_t strides[], uint32_t channelCount, uint32_t frames) {
    if(!supported.load(std::memory_order_relaxed) || channelCount==0 || channelCount>8) return;
    const bool specOn=spectrumActive.load(std::memory_order_relaxed);
    const bool eqOn=enabled.load(std::memory_order_relaxed);
    if(!eqOn && !specOn) return;
    beginBuffer();
    if(specOn) {
      size_t w=write.load(std::memory_order_relaxed);
      const size_t r=read.load(std::memory_order_acquire);
      const float invChannels=1.f/static_cast<float>(channelCount);
      for(uint32_t frame=0;frame<frames;frame++) {
        float mono=0;
        for(uint32_t channel=0;channel<channelCount;channel++) {
          float& sample=channels[channel][frame*strides[channel]];
          if(active) {
            double value=std::isfinite(sample)?sample*preamp:0;
            for(size_t band=0;band<10;band++) {
              const auto& f=filters[band]; auto& state=memory[channel][band];
              const double output=f.b0*value+state.z1;
              state.z1=f.b1*value-f.a1*output+state.z2;
              state.z2=f.b2*value-f.a2*output;
              value=output;
            }
            sample=std::isfinite(value)?static_cast<float>(std::clamp(value,-1.,1.)):0;
          }
          mono+=std::isfinite(sample)?sample:0;
        }
        const size_t next=(w+1)&(ringSize-1);
        if(next!=r) {
          ring[w]=mono*invChannels; w=next;
        }
      }
      write.store(w,std::memory_order_release);
    } else if(active) {
      for(uint32_t frame=0;frame<frames;frame++) {
        for(uint32_t channel=0;channel<channelCount;channel++) {
          float& sample=channels[channel][frame*strides[channel]];
          double value=std::isfinite(sample)?sample*preamp:0;
          for(size_t band=0;band<10;band++) {
            const auto& f=filters[band]; auto& state=memory[channel][band];
            const double output=f.b0*value+state.z1;
            state.z1=f.b1*value-f.a1*output+state.z2;
            state.z2=f.b2*value-f.a2*output;
            value=output;
          }
          sample=std::isfinite(value)?static_cast<float>(std::clamp(value,-1.,1.)):0;
        }
      }
    }
  }
  std::array<float,32> spectrum() {
    size_t index=read.load(std::memory_order_relaxed), end=write.load(std::memory_order_acquire);
    while(index!=end) {
      history[historyPosition]=ring[index]; historyPosition=(historyPosition+1)&(fftSize-1);
      historyCount=std::min(historyCount+1,fftSize); index=(index+1)&(ringSize-1);
    }
    read.store(index,std::memory_order_release);
    std::array<float,32> result{};
    if(historyCount<fftSize || !supported.load(std::memory_order_relaxed)) return result;
    std::array<std::complex<float>,fftSize> bins{};
    for(size_t i=0;i<fftSize;i++) bins[i]={history[(historyPosition+i)&(fftSize-1)]*hannWindow[i],0};
    for(size_t i=1,j=0;i<fftSize;i++) {
      size_t bit=fftSize>>1; for(;j&bit;bit>>=1) j^=bit; j^=bit;
      if(i<j) std::swap(bins[i],bins[j]);
    }
    size_t stage=0;
    for(size_t length=2;length<=fftSize;length<<=1,stage++) {
      const std::complex<float> root=fftRoots[stage];
      const size_t half=length>>1;
      for(size_t start=0;start<fftSize;start+=length) {
        std::complex<float> weight(1,0);
        for(size_t offset=0;offset<half;offset++) {
          const auto even=bins[start+offset], odd=bins[start+offset+half]*weight;
          bins[start+offset]=even+odd; bins[start+offset+half]=even-odd; weight*=root;
        }
      }
    }
    ensureBandBounds(sampleRate.load(std::memory_order_relaxed));
    const float norm=4.f/static_cast<float>(fftSize);
    for(size_t band=0;band<32;band++) {
      const auto [first,last]=bandBounds[band];
      float peakSq=0;
      for(size_t bin=first;bin<last;bin++) {
        const float re=bins[bin].real(), im=bins[bin].imag();
        const float magSq=re*re+im*im;
        if(magSq>peakSq) peakSq=magSq;
      }
      const float peak=std::sqrt(peakSq)*norm;
      result[band]=std::clamp((20*std::log10(std::max(peak,1e-6f))+80)/80,0.f,1.f);
    }
    return result;
  }
};
}
