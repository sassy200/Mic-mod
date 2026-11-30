#pragma once
#include <cmath>
#include <cstdint>
#include <algorithm>
#include <atomic>
#include <array>
#include <vector>

namespace MicModDSP {

    enum ParameterAddress : uint64_t {
        ParamInputGain = 0,
        ParamSourceMic = 1,
        ParamSourceLowCut = 2,
        ParamSourcePattern = 3,
        ParamSourceProximity = 4,
        ParamModeledMic = 5,
        ParamModeledLowCut = 6,
        ParamModeledPattern = 7,
        ParamModeledProximity = 8,
        ParamPreserveBass = 9,
        ParamPreserveTreble = 10,
        ParamTubeDrive = 11,
        ParamOutputGain = 12,
        ParamAutoGain = 13,
        ParamBypass = 14
    };

    enum class FilterType {
        Bypass = 0,
        LowShelf,
        HighShelf,
        Peaking,
        HighPass,
        LowPass
    };

    struct EQBand {
        FilterType type = FilterType::Bypass;
        float freq = 1000.0f;
        float gainDb = 0.0f;
        float q = 0.707f;
    };

    struct MicProfile {
        const char* name;
        const char* category;
        int allowedPatternsMask; // bit 0: Omni, bit 1: Cardioid, bit 2: Supercardioid, bit 3: Fig-8
        int defaultPattern;
        float proximityFactor;   // Capsule diaphragm proximity sensitivity
        float makeupDb;          // Auto-gain loudness normalization
        std::array<EQBand, 5> bands;
    };

    class Biquad {
    public:
        void reset() { z1 = z2 = 0.0; }

        void configure(FilterType type, double sampleRate, double freq, double gainDb, double q) {
            if (type == FilterType::Bypass || sampleRate <= 0.0) {
                b0 = 1.0; b1 = b2 = a1 = a2 = 0.0;
                return;
            }
            freq = std::clamp(freq, 15.0, sampleRate * 0.46);
            q = std::max(0.1, q);

            const double w0 = 2.0 * M_PI * freq / sampleRate;
            const double cosw0 = std::cos(w0);
            const double sinw0 = std::sin(w0);
            const double alpha = sinw0 / (2.0 * q);
            const double A = std::pow(10.0, gainDb / 40.0);

            double a0 = 1.0;
            switch (type) {
                case FilterType::Peaking:
                b0 = 1.0 + alpha * A;
                b1 = -2.0 * cosw0;
                b2 = 1.0 - alpha * A;
                a0 = 1.0 + alpha / A;
                a1 = -2.0 * cosw0;
                a2 = 1.0 - alpha / A;
                break;
                case FilterType::LowShelf: {
                    const double sq = 2.0 * std::sqrt(A) * alpha;
                    b0 = A * ((A + 1.0) - (A - 1.0) * cosw0 + sq);
                    b1 = 2.0 * A * ((A - 1.0) - (A + 1.0) * cosw0);
                    b2 = A * ((A + 1.0) - (A - 1.0) * cosw0 - sq);
                    a0 = (A + 1.0) + (A - 1.0) * cosw0 + sq;
                    a1 = -2.0 * ((A - 1.0) + (A + 1.0) * cosw0);
                    a2 = (A + 1.0) + (A - 1.0) * cosw0 - sq;
                    break;
                }
                case FilterType::HighShelf: {
                    const double sq = 2.0 * std::sqrt(A) * alpha;
                    b0 = A * ((A + 1.0) + (A - 1.0) * cosw0 + sq);
                    b1 = -2.0 * A * ((A - 1.0) + (A + 1.0) * cosw0);
                    b2 = A * ((A + 1.0) + (A - 1.0) * cosw0 - sq);
                    a0 = (A + 1.0) - (A - 1.0) * cosw0 + sq;
                    a1 = 2.0 * ((A - 1.0) - (A + 1.0) * cosw0);
                    a2 = (A + 1.0) - (A - 1.0) * cosw0 - sq;
                    break;
                }
                case FilterType::HighPass:
                b0 = (1.0 + cosw0) * 0.5;
                b1 = -(1.0 + cosw0);
                b2 = (1.0 + cosw0) * 0.5;
                a0 = 1.0 + alpha;
                a1 = -2.0 * cosw0;
                a2 = 1.0 - alpha;
                break;
                case FilterType::LowPass:
                b0 = (1.0 - cosw0) * 0.5;
                b1 = 1.0 - cosw0;
                b2 = (1.0 - cosw0) * 0.5;
                a0 = 1.0 + alpha;
                a1 = -2.0 * cosw0;
                a2 = 1.0 - alpha;
                break;
                default:
                b0 = 1.0; b1 = b2 = a1 = a2 = 0.0;
                return;
            }
            b0 /= a0; b1 /= a0; b2 /= a0;
            a1 /= a0; a2 /= a0;
        }

        inline float process(float in) {
            const double out = b0 * in + z1;
            z1 = b1 * in - a1 * out + z2;
            z2 = b2 * in - a2 * out;
            return static_cast<float>(out);
        }

    private:
        double b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0;
        double z1 = 0.0, z2 = 0.0;
    };

    // 4th-order Linkwitz-Riley (LR4) Phase-Coherent Crossover at 400 Hz
    struct LR4Crossover {
        Biquad lp1, lp2, hp1, hp2;
        void configure(double sampleRate, double freq = 400.0) {
            lp1.configure(FilterType::LowPass, sampleRate, freq, 0.0, 0.7071);
            lp2.configure(FilterType::LowPass, sampleRate, freq, 0.0, 0.7071);
            hp1.configure(FilterType::HighPass, sampleRate, freq, 0.0, 0.7071);
            hp2.configure(FilterType::HighPass, sampleRate, freq, 0.0, 0.7071);
        }
        void reset() { lp1.reset(); lp2.reset(); hp1.reset(); hp2.reset(); }
        inline void process(float in, float& lowOut, float& highOut) {
            lowOut = lp2.process(lp1.process(in));
            highOut = hp2.process(hp1.process(in));
        }
    };

    // 1st-order 10Hz DC Blocker after asymmetric tube saturation
    struct DCBlocker {
        double xm1 = 0.0, ym1 = 0.0, R = 0.9985;
        void configure(double sampleRate) {
            R = 1.0 - (2.0 * M_PI * 10.0 / std::max(8000.0, sampleRate));
            R = std::clamp(R, 0.99, 0.9999);
        }
        void reset() { xm1 = ym1 = 0.0; }
        inline float process(float x) {
            const double y = x - xm1 + R * ym1;
            xm1 = x;
            ym1 = y;
            return static_cast<float>(y);
        }
    };

    inline const std::vector<MicProfile>& getSourceMicProfiles() {
        static const std::vector<MicProfile> list = {
            {"Bypass (Flat)", "Bypass", 0b1111, 1, 0.0f, 0.0f, {}},
            {"iPad 9 Built-in Mic", "Built-in", 0b0001, 0, 0.15f, 0.5f, {{
                        {FilterType::LowShelf, 130.0f, +3.8f, 0.7f},
                        {FilterType::Peaking, 420.0f, -1.5f, 1.1f},
                        {FilterType::Peaking, 3800.0f, -4.2f, 1.8f},
                        {FilterType::Peaking, 7500.0f, -2.0f, 1.5f},
                        {FilterType::HighShelf, 13500.0f, +2.5f, 0.8f}
            }}},
            {"EarPods / Wired Headset", "Built-in", 0b0001, 0, 0.25f, 1.0f, {{
                        {FilterType::LowShelf, 160.0f, +4.5f, 0.75f},
                        {FilterType::Peaking, 900.0f, -2.5f, 1.2f},
                        {FilterType::Peaking, 3200.0f, -3.5f, 1.6f},
                        {FilterType::HighShelf, 9500.0f, +3.0f, 0.8f},
                        {}
            }}},
            {"Generic Condenser", "Generic", 0b1111, 1, 0.85f, 0.0f, {{
                        {FilterType::Peaking, 9500.0f, -2.2f, 1.6f},
                        {FilterType::LowShelf, 100.0f, +0.8f, 0.7f},
                        {}, {}, {}
            }}},
            {"Generic Dynamic", "Generic", 0b0010, 1, 1.0f, 1.2f, {{
                        {FilterType::Peaking, 220.0f, -2.0f, 1.1f},
                        {FilterType::Peaking, 4500.0f, -2.5f, 1.5f},
                        {FilterType::HighShelf, 10500.0f, +3.5f, 0.75f},
                        {}, {}
            }}},
            {"Shure SM58", "Dynamic", 0b0010, 1, 1.0f, 1.5f, {{
                        {FilterType::LowShelf, 180.0f, -2.5f, 0.8f},
                        {FilterType::Peaking, 4800.0f, -3.5f, 1.7f},
                        {FilterType::HighShelf, 11000.0f, +4.2f, 0.75f},
                        {}, {}
            }}},
            {"Shure SM57", "Dynamic", 0b0010, 1, 1.0f, 1.2f, {{
                        {FilterType::Peaking, 240.0f, -1.8f, 1.0f},
                        {FilterType::Peaking, 5800.0f, -4.0f, 1.8f},
                        {FilterType::HighShelf, 11500.0f, +3.8f, 0.75f},
                        {}, {}
            }}},
            {"Rode NT1-A", "Condenser", 0b0010, 1, 0.85f, -0.5f, {{
                        {FilterType::Peaking, 10500.0f, -3.5f, 1.8f},
                        {FilterType::Peaking, 140.0f, -1.2f, 0.9f},
                        {}, {}, {}
            }}},
            {"Audio-Technica AT2020", "Condenser", 0b0010, 1, 0.8f, 0.0f, {{
                        {FilterType::LowShelf, 110.0f, +1.5f, 0.7f},
                        {FilterType::Peaking, 8500.0f, -2.8f, 1.6f},
                        {}, {}, {}
            }}},
            {"Neumann TLM 103", "Condenser", 0b0010, 1, 0.9f, -0.8f, {{
                        {FilterType::Peaking, 9000.0f, -3.0f, 1.5f},
                        {FilterType::HighShelf, 13000.0f, -1.8f, 0.8f},
                        {}, {}, {}
            }}}
        };
        return list;
    }

    inline const std::vector<MicProfile>& getModeledMicProfiles() {
        static const std::vector<MicProfile> list = {
            {"Bypass (Neutral)", "Bypass", 0b1111, 1, 0.0f, 0.0f, {}},
            // Tube Condensers
            {"C-800G Modern Air", "Tube Condenser", 0b1010, 1, 0.9f, -1.2f, {{
                        {FilterType::LowShelf, 120.0f, -1.5f, 0.75f},
                        {FilterType::Peaking, 350.0f, -1.2f, 1.1f},
                        {FilterType::Peaking, 5500.0f, +2.2f, 1.4f},
                        {FilterType::HighShelf, 10500.0f, +4.8f, 0.75f},
                        {}
            }}},
            {"U-47 Vintage Tube", "Tube Condenser", 0b1010, 1, 1.15f, -1.0f, {{
                        {FilterType::LowShelf, 180.0f, +2.6f, 0.7f},
                        {FilterType::Peaking, 650.0f, -1.0f, 1.0f},
                        {FilterType::Peaking, 4200.0f, +3.2f, 1.5f},
                        {FilterType::LowPass, 16500.0f, 0.0f, 0.7f},
                        {}
            }}},
            {"ELA M 251 Silky", "Tube Condenser", 0b1011, 1, 0.95f, -1.0f, {{
                        {FilterType::LowShelf, 110.0f, +1.2f, 0.7f},
                        {FilterType::Peaking, 2800.0f, +1.5f, 1.2f},
                        {FilterType::HighShelf, 9500.0f, +3.8f, 0.75f},
                        {}, {}
            }}},
            {"C-12 VR Bright", "Tube Condenser", 0b1111, 1, 0.95f, -1.2f, {{
                        {FilterType::Peaking, 280.0f, -1.5f, 1.0f},
                        {FilterType::Peaking, 6500.0f, +2.8f, 1.4f},
                        {FilterType::HighShelf, 11500.0f, +4.2f, 0.75f},
                        {}, {}
            }}},
            {"U-67 Classic Tube", "Tube Condenser", 0b1011, 1, 1.1f, -0.8f, {{
                        {FilterType::LowShelf, 160.0f, +2.2f, 0.75f},
                        {FilterType::Peaking, 3200.0f, +2.4f, 1.4f},
                        {FilterType::HighShelf, 12000.0f, -1.8f, 0.8f},
                        {}, {}
            }}},
            {"M-49 Warm Tube", "Tube Condenser", 0b1011, 1, 1.15f, -0.8f, {{
                        {FilterType::LowShelf, 200.0f, +3.0f, 0.7f},
                        {FilterType::Peaking, 3600.0f, +2.0f, 1.3f},
                        {FilterType::HighShelf, 11000.0f, -1.5f, 0.8f},
                        {}, {}
            }}},
            // FET Condensers
            {"U-87 Ai Studio", "FET Condenser", 0b1011, 1, 0.95f, -0.8f, {{
                        {FilterType::Peaking, 260.0f, -1.0f, 1.0f},
                        {FilterType::Peaking, 4800.0f, +2.8f, 1.5f},
                        {FilterType::HighShelf, 10000.0f, +1.8f, 0.8f},
                        {}, {}
            }}},
            {"C-414 B-ULS", "FET Condenser", 0b1111, 1, 0.85f, -0.5f, {{
                        {FilterType::Peaking, 3500.0f, +1.6f, 1.3f},
                        {FilterType::HighShelf, 11000.0f, +2.6f, 0.75f},
                        {}, {}, {}
            }}},
            {"TLM-103 Modern", "FET Condenser", 0b0010, 1, 0.9f, -0.8f, {{
                        {FilterType::Peaking, 8800.0f, +3.2f, 1.5f},
                        {FilterType::HighShelf, 13000.0f, +1.8f, 0.8f},
                        {}, {}, {}
            }}},
            // Dynamics
            {"SM-7B Broadcast", "Dynamic", 0b0010, 1, 1.05f, +0.5f, {{
                        {FilterType::LowShelf, 150.0f, +2.2f, 0.75f},
                        {FilterType::Peaking, 2800.0f, +2.6f, 1.3f},
                        {FilterType::Peaking, 5200.0f, +1.8f, 1.5f},
                        {FilterType::HighShelf, 11500.0f, -2.5f, 0.8f},
                        {}
            }}},
            {"RE-20 Variable-D", "Dynamic", 0b0010, 1, 0.35f, +0.5f, {{
                        {FilterType::LowShelf, 120.0f, +1.8f, 0.7f},
                        {FilterType::Peaking, 3800.0f, +2.2f, 1.4f},
                        {FilterType::HighShelf, 11000.0f, -2.0f, 0.8f},
                        {}, {}
            }}},
            {"MD-421 Classic", "Dynamic", 0b0010, 1, 1.0f, 0.0f, {{
                        {FilterType::Peaking, 4500.0f, +3.5f, 1.6f},
                        {FilterType::LowShelf, 130.0f, -1.2f, 0.75f},
                        {}, {}, {}
            }}},
            // Ribbons
            {"4038 Studio Ribbon", "Ribbon", 0b1000, 3, 1.4f, +1.2f, {{
                        {FilterType::LowShelf, 170.0f, +3.8f, 0.7f},
                        {FilterType::Peaking, 1400.0f, -1.2f, 1.0f},
                        {FilterType::HighShelf, 7500.0f, -4.5f, 0.75f},
                        {FilterType::LowPass, 13500.0f, 0.0f, 0.7f},
                        {}
            }}},
            {"R-121 Modern Ribbon", "Ribbon", 0b1000, 3, 1.3f, +0.8f, {{
                        {FilterType::LowShelf, 150.0f, +3.0f, 0.7f},
                        {FilterType::Peaking, 3200.0f, +1.2f, 1.3f},
                        {FilterType::HighShelf, 9000.0f, -2.8f, 0.75f},
                        {}, {}
            }}}
        };
        return list;
    }
    class Kernel {
    public:
        Kernel() {
            setParameter(ParamInputGain, 0.0f);
            setParameter(ParamSourceMic, 1.0f);     // Default: iPad 9 Built-in Mic
            setParameter(ParamSourceLowCut, 0.0f);
            setParameter(ParamSourcePattern, 0.0f);   // Omni
            setParameter(ParamSourceProximity, 6.0f); // 6 inches
            setParameter(ParamModeledMic, 1.0f);      // Default: C-800G Modern Air
            setParameter(ParamModeledLowCut, 0.0f);
            setParameter(ParamModeledPattern, 1.0f);  // Cardioid
            setParameter(ParamModeledProximity, 4.0f);// 4 inches
            setParameter(ParamPreserveBass, 0.0f);
            setParameter(ParamPreserveTreble, 0.0f);
            setParameter(ParamTubeDrive, 25.0f);      // 25% warm tube
            setParameter(ParamOutputGain, 0.0f);
            setParameter(ParamAutoGain, 1.0f);
            setParameter(ParamBypass, 0.0f);
        }
        void init(int channelCount, double sampleRate) {
            this->sampleRate = std::max(8000.0, sampleRate);
            this->channels = std::clamp(channelCount, 1, 2);
            smoothCoeff = 1.0f - std::exp(-1.0f / (0.005f * static_cast<float>(this->sampleRate)));
            for (int c = 0; c < 2; ++c) {
                for (auto& b : srcEQ[c]) b.reset();
                for (auto& b : modEQ[c]) b.reset();
                srcLowCutFilter[c].reset();
                srcProxFilter[c].reset();
                modLowCutFilter[c].reset();
                modProxFilter[c].reset();
                srcCrossover[c].configure(this->sampleRate, 400.0);
                modCrossover[c].configure(this->sampleRate, 400.0);
                dcBlocker[c].configure(this->sampleRate);
                dcBlocker[c].reset();
            }
            updateFilters();
        }
        void reset() {
            for (int c = 0; c < 2; ++c) {
                for (auto& b : srcEQ[c]) b.reset();
                for (auto& b : modEQ[c]) b.reset();
                srcLowCutFilter[c].reset();
                srcProxFilter[c].reset();
                modLowCutFilter[c].reset();
                modProxFilter[c].reset();
                srcCrossover[c].reset();
                modCrossover[c].reset();
                dcBlocker[c].reset();
            }
        }
        void setParameter(uint64_t address, float value) {
            if (address < 16) {
                params[address].store(value, std::memory_order_relaxed);
                filtersDirty.store(true, std::memory_order_release);
            }
        }
        float getParameter(uint64_t address) const {
            return (address < 16) ? params[address].load(std::memory_order_relaxed) : 0.0f;
        }
        float getInputPeak() const { return inputPeak.load(std::memory_order_relaxed); }
        float getOutputPeak() const { return outputPeak.load(std::memory_order_relaxed); }
        void process(const float* inL, const float* inR, float* outL, float* outR, int frameCount) {
            if (frameCount <= 0 || !inL || !outL) return;
            if (filtersDirty.exchange(false, std::memory_order_acquire)) {
                updateFilters();
            }
            const bool bypassed = params[ParamBypass].load(std::memory_order_relaxed) > 0.5f;
            const float targetInGain = std::pow(10.0f, params[ParamInputGain].load(std::memory_order_relaxed) / 20.0f);
            const float rawOutDb = params[ParamOutputGain].load(std::memory_order_relaxed);
            const bool autoGain = params[ParamAutoGain].load(std::memory_order_relaxed) > 0.5f;
            const float totalOutDb = rawOutDb + (autoGain ? cachedMakeupDb : 0.0f);
            const float targetOutGain = std::pow(10.0f, totalOutDb / 20.0f);
            const float targetDrive = std::clamp(params[ParamTubeDrive].load(std::memory_order_relaxed) / 100.0f, 0.0f, 1.0f);
            const bool presBass = params[ParamPreserveBass].load(std::memory_order_relaxed) > 0.5f;
            const bool presTreb = params[ParamPreserveTreble].load(std::memory_order_relaxed) > 0.5f;
            float maxIn = 0.0f;
            float maxOut = 0.0f;
            for (int i = 0; i < frameCount; ++i) {
                curInGain += smoothCoeff * (targetInGain - curInGain);
                curOutGain += smoothCoeff * (targetOutGain - curOutGain);
                curDrive += smoothCoeff * (targetDrive - curDrive);
                const float rawL = inL[i];
                const float rawR = inR ? inR[i] : rawL;
                maxIn = std::max(maxIn, std::max(std::fabs(rawL), std::fabs(rawR)));
                if (bypassed) {
                    outL[i] = sanitize(rawL);
                    if (outR) outR[i] = sanitize(rawR);
                    maxOut = maxIn;
                    continue;
                }
                const float sig[2] = { rawL * curInGain, rawR * curInGain };
                float res[2] = { 0.0f, 0.0f };
                const int numCh = (inR && outR) ? 2 : 1;
                for (int c = 0; c < numCh; ++c) {
                    // Stage 2: Source Compensation
                    float s = srcLowCutFilter[c].process(sig[c]);
                    s = srcProxFilter[c].process(s);
                    for (int b = 0; b < 5; ++b) {
                        s = srcEQ[c][b].process(s);
                    }
                    const float compensatedSource = s;
                    // Stage 3: Modeled Capsule
                    float m = modProxFilter[c].process(compensatedSource);
                    for (int b = 0; b < 5; ++b) {
                        m = modEQ[c][b].process(m);
                    }
                    m = modLowCutFilter[c].process(m);
                    // Stage 4: Phase-Aligned Preserve Source Crossover (LR4 @ 400Hz)
                    if (presBass || presTreb) {
                        float srcLo = 0.0f, srcHi = 0.0f;
                        float modLo = 0.0f, modHi = 0.0f;
                        srcCrossover[c].process(compensatedSource, srcLo, srcHi);
                        modCrossover[c].process(m, modLo, modHi);
                        m = (presBass ? srcLo : modLo) + (presTreb ? srcHi : modHi);
                    }
                    // Stage 5: WARM-style Asymmetric Tube Saturation + 10Hz DC Blocker
                    if (curDrive > 0.001f) {
                        const float driveAmount = 1.0f + curDrive * 3.2f; // Up to +10dB internal drive
                        const float x = m * driveAmount;
                        // Asymmetric soft saturation (even 2nd + odd 3rd harmonics)
                        const float bias = 0.14f * curDrive;
                        const float shaped = std::tanh(x + bias) - std::tanh(bias);
                        const float normalized = shaped / std::tanh(driveAmount);
                        m = dcBlocker[c].process(m * (1.0f - curDrive * 0.65f) + normalized * (curDrive * 0.65f));
                    }
                    res[c] = sanitize(m * curOutGain);
                    maxOut = std::max(maxOut, std::fabs(res[c]));
                }
                outL[i] = res[0];
                if (outR) {
                    outR[i] = (numCh == 2) ? res[1] : res[0];
                }
            }
            // Smooth meter decay
            const float prevIn = inputPeak.load(std::memory_order_relaxed);
            const float prevOut = outputPeak.load(std::memory_order_relaxed);
            inputPeak.store(std::max(maxIn, prevIn * 0.88f), std::memory_order_relaxed);
            outputPeak.store(std::max(maxOut, prevOut * 0.88f), std::memory_order_relaxed);
        }
        // Compute magnitude response (dB) at frequency f for SwiftUI EQ visualizer
        float evaluateCurveDb(float freq, int mode) const {
            // mode 0 = Source Curve, 1 = Modeled Curve, 2 = Combined Net Curve
            const auto& srcList = getSourceMicProfiles();
            const auto& modList = getModeledMicProfiles();
            const int sIdx = std::clamp(static_cast<int>(params[ParamSourceMic].load()), 0, static_cast<int>(srcList.size()) - 1);
            const int mIdx = std::clamp(static_cast<int>(params[ParamModeledMic].load()), 0, static_cast<int>(modList.size()) - 1);
            auto evalBands = [&](const MicProfile& p, float proxInches, int pattern, bool isInverse) {
                float db = 0.0f;
                for (const auto& band : p.bands) {
                    if (band.type == FilterType::Bypass) continue;
                    const float ratio = freq / std::max(20.0f, band.freq);
                    const float oct = std::log2(ratio);
                    if (band.type == FilterType::Peaking) {
                        const float bw = 1.0f / std::max(0.2f, band.q);
                        db += band.gainDb * std::exp(-0.5f * (oct / (bw * 0.6f)) * (oct / (bw * 0.6f)));
                    } else if (band.type == FilterType::LowShelf) {
                        db += band.gainDb / (1.0f + std::pow(ratio, 2.2f));
                    } else if (band.type == FilterType::HighShelf) {
                        db += band.gainDb / (1.0f + std::pow(1.0f / std::max(0.01f, ratio), 2.2f));
                    } else if (band.type == FilterType::LowPass && freq > band.freq) {
                        db -= 12.0f * std::log2(ratio);
                    }
                }
                const float patMult = (pattern == 0) ? 0.0f : (pattern == 3 ? 1.45f : 1.0f);
                if (proxInches < 35.5f && p.proximityFactor > 0.01f) {
                    const float proxDb = (1.0f - (proxInches - 1.0f) / 35.0f) * 6.5f * p.proximityFactor * patMult;
                    const float lowWeight = 1.0f / (1.0f + std::pow(freq / 125.0f, 2.0f));
                    db += (isInverse ? -proxDb : proxDb) * lowWeight;
                }
                return db;
            };
            const float srcDb = evalBands(srcList[sIdx], params[ParamSourceProximity].load(), static_cast<int>(params[ParamSourcePattern].load()), true);
            const float modDb = evalBands(modList[mIdx], params[ParamModeledProximity].load(), static_cast<int>(params[ParamModeledPattern].load()), false);
            if (mode == 0) return srcDb;
            if (mode == 1) return modDb;
            return srcDb + modDb;
        }
    private:
        static inline float sanitize(float x) {
            return std::isfinite(x) ? std::clamp(x, -4.0f, 4.0f) : 0.0f;
        }
        void updateFilters() {
            const auto& srcList = getSourceMicProfiles();
            const auto& modList = getModeledMicProfiles();
            const int sIdx = std::clamp(static_cast<int>(params[ParamSourceMic].load(std::memory_order_relaxed)), 0, static_cast<int>(srcList.size()) - 1);
            const int mIdx = std::clamp(static_cast<int>(params[ParamModeledMic].load(std::memory_order_relaxed)), 0, static_cast<int>(modList.size()) - 1);
            const auto& sMic = srcList[sIdx];
            const auto& mMic = modList[mIdx];
            cachedMakeupDb = sMic.makeupDb + mMic.makeupDb;
            // Source Low-Cut Inverse Restoration
            const float srcCutFreqs[5] = { 0.0f, 75.0f, 80.0f, 100.0f, 150.0f };
            const int sCutIdx = std::clamp(static_cast<int>(params[ParamSourceLowCut].load(std::memory_order_relaxed)), 0, 4);
            const float sCutGain = (sCutIdx > 0) ? +5.5f : 0.0f;
            // Source Proximity Subtraction
            const float sProxIn = std::clamp(params[ParamSourceProximity].load(std::memory_order_relaxed), 1.0f, 36.0f);
            const int sPat = std::clamp(static_cast<int>(params[ParamSourcePattern].load(std::memory_order_relaxed)), 0, 3);
            const float sPatMult = (sPat == 0) ? 0.0f : (sPat == 3 ? 1.45f : 1.0f);
            const float sProxDb = (sProxIn < 35.5f) ? -(1.0f - (sProxIn - 1.0f) / 35.0f) * 6.5f * sMic.proximityFactor * sPatMult : 0.0f;
            // Modeled Low-Cut Filter
            const float modCutFreqs[5] = { 0.0f, 40.0f, 80.0f, 100.0f, 160.0f };
            const int mCutIdx = std::clamp(static_cast<int>(params[ParamModeledLowCut].load(std::memory_order_relaxed)), 0, 4);
            // Modeled Proximity Boost
            const float mProxIn = std::clamp(params[ParamModeledProximity].load(std::memory_order_relaxed), 1.0f, 36.0f);
            const int mPat = std::clamp(static_cast<int>(params[ParamModeledPattern].load(std::memory_order_relaxed)), 0, 3);
            const float mPatMult = (mPat == 0) ? 0.0f : (mPat == 3 ? 1.45f : 1.0f);
            const float mProxDb = (mProxIn < 35.5f) ? +(1.0f - (mProxIn - 1.0f) / 35.0f) * 6.5f * mMic.proximityFactor * mPatMult : 0.0f;
            for (int c = 0; c < 2; ++c) {
                for (int b = 0; b < 5; ++b) {
                    srcEQ[c][b].configure(sMic.bands[b].type, sampleRate, sMic.bands[b].freq, sMic.bands[b].gainDb, sMic.bands[b].q);
                    modEQ[c][b].configure(mMic.bands[b].type, sampleRate, mMic.bands[b].freq, mMic.bands[b].gainDb, mMic.bands[b].q);
                }
                srcLowCutFilter[c].configure(sCutIdx > 0 ? FilterType::LowShelf : FilterType::Bypass, sampleRate, srcCutFreqs[sCutIdx], sCutGain, 0.707);
                srcProxFilter[c].configure(std::fabs(sProxDb) > 0.05f ? FilterType::LowShelf : FilterType::Bypass, sampleRate, 120.0, sProxDb, 0.65);
                modLowCutFilter[c].configure(mCutIdx > 0 ? FilterType::HighPass : FilterType::Bypass, sampleRate, modCutFreqs[mCutIdx], 0.0, 0.707);
                modProxFilter[c].configure(std::fabs(mProxDb) > 0.05f ? FilterType::LowShelf : FilterType::Bypass, sampleRate, 120.0, mProxDb, 0.65);
            }
        }
        double sampleRate = 44100.0;
        int channels = 2;
        float smoothCoeff = 0.005f;
        float curInGain = 1.0f;
        float curOutGain = 1.0f;
        float curDrive = 0.25f;
        float cachedMakeupDb = 0.0f;
        std::atomic<float> params[16]{};
        std::atomic<bool> filtersDirty{true};
        std::atomic<float> inputPeak{0.0f};
        std::atomic<float> outputPeak{0.0f};
        Biquad srcEQ[2][5];
        Biquad modEQ[2][5];
        Biquad srcLowCutFilter[2];
        Biquad srcProxFilter[2];
        Biquad modLowCutFilter[2];
        Biquad modProxFilter[2];
        LR4Crossover srcCrossover[2];
        LR4Crossover modCrossover[2];
        DCBlocker dcBlocker[2];
    };
} // namespace MicModDSP
