import AudioToolbox
import AVFoundation

public enum MicModParamAddress: AUParameterAddress {
    case inputGain = 0
    case sourceMic = 1
    case sourceLowCut = 2
    case sourcePattern = 3
    case sourceProximity = 4
    case modeledMic = 5
    case modeledLowCut = 6
    case modeledPattern = 7
    case modeledProximity = 8
    case preserveBass = 9
    case preserveTreble = 10
    case tubeDrive = 11
    case outputGain = 12
    case autoGain = 13
    case bypass = 14
}

public final class MicModAudioUnit: AUAudioUnit {
    public let kernelAdapter = MicModDSPKernelAdapter()

    private var _inputBusses: AUAudioUnitBusArray!
    private var _outputBusses: AUAudioUnitBusArray!
    private var _parameterTree: AUParameterTree!
    private var _factoryPresets: [AUAudioUnitPreset] = []
    private var _currentPreset: AUAudioUnitPreset?

    public override init(componentDescription: AudioComponentDescription,
                         options: AudioComponentInstantiationOptions = []) throws {
        try super.init(componentDescription: componentDescription, options: options)

        guard let defaultFormat = AVAudioFormat(standardFormatWithSampleRate: 44100.0, channels: 2) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }

        let inBus = try AUAudioUnitBus(format: defaultFormat)
        let outBus = try AUAudioUnitBus(format: defaultFormat)
        inBus.maximumChannelCount = 2
        outBus.maximumChannelCount = 2

        _inputBusses = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [inBus])
        _outputBusses = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [outBus])

        maximumFramesToRender = 4096
        setupParameters()
        setupFactoryPresets()
    }

    public override var inputBusses: AUAudioUnitBusArray { _inputBusses }
    public override var outputBusses: AUAudioUnitBusArray { _outputBusses }
    public override var parameterTree: AUParameterTree? {
        get { _parameterTree }
        set { _parameterTree = newValue }
    }

    public override var canProcessInPlace: Bool { true }

    public override var channelCapabilities: [NSNumber]? {
        return [1, 1, 1, 2, 2, 2]
    }

    public override func allocateRenderResources() throws {
        try super.allocateRenderResources()
        let outFormat = _outputBusses[0].format
        if outFormat.commonFormat != .pcmFormatFloat32 || outFormat.isInterleaved {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        kernelAdapter.allocateRenderResources(
            withChannels: Int(outFormat.channelCount),
            sampleRate: outFormat.sampleRate
        )
    }

    public override func deallocateRenderResources() {
        kernelAdapter.reset()
        super.deallocateRenderResources()
    }

    public override var internalRenderBlock: AUInternalRenderBlock {
        kernelAdapter.internalRenderBlock()
    }

    private func setupParameters() {
        let srcCount = Float(max(1, kernelAdapter.sourceMicNames().count - 1))
        let modCount = Float(max(1, kernelAdapter.modeledMicNames().count - 1))

        let pIn = AUParameterTree.createParameter(
            withIdentifier: "inputGain", name: "Input Gain",
            address: MicModParamAddress.inputGain.rawValue,
            min: -18.0, max: 18.0, unit: .decibels, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable, .flag_CanRamp],
            valueStrings: nil, dependentParameters: nil
        )
        let pSrcMic = AUParameterTree.createParameter(
            withIdentifier: "sourceMic", name: "Source Mic",
            address: MicModParamAddress.sourceMic.rawValue,
            min: 0, max: srcCount, unit: .indexed, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable],
            valueStrings: kernelAdapter.sourceMicNames(), dependentParameters: nil
        )
        let pSrcCut = AUParameterTree.createParameter(
            withIdentifier: "sourceLowCut", name: "Source Low-Cut",
            address: MicModParamAddress.sourceLowCut.rawValue,
            min: 0, max: 4, unit: .indexed, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable],
            valueStrings: ["Flat", "75 Hz", "80 Hz", "100 Hz", "150 Hz"], dependentParameters: nil
        )
        let pSrcPat = AUParameterTree.createParameter(
            withIdentifier: "sourcePattern", name: "Source Pattern",
            address: MicModParamAddress.sourcePattern.rawValue,
            min: 0, max: 3, unit: .indexed, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable],
            valueStrings: ["Omni", "Cardioid", "Super", "Fig-8"], dependentParameters: nil
        )
        let pSrcProx = AUParameterTree.createParameter(
            withIdentifier: "sourceProximity", name: "Source Proximity",
            address: MicModParamAddress.sourceProximity.rawValue,
            min: 1.0, max: 36.0, unit: .generic, unitName: "in",
            flags: [.flag_IsReadable, .flag_IsWritable, .flag_CanRamp],
            valueStrings: nil, dependentParameters: nil
        )
        let pModMic = AUParameterTree.createParameter(
            withIdentifier: "modeledMic", name: "Modeled Mic",
            address: MicModParamAddress.modeledMic.rawValue,
            min: 0, max: modCount, unit: .indexed, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable],
            valueStrings: kernelAdapter.modeledMicNames(), dependentParameters: nil
        )
        let pModCut = AUParameterTree.createParameter(
            withIdentifier: "modeledLowCut", name: "Modeled Low-Cut",
            address: MicModParamAddress.modeledLowCut.rawValue,
            min: 0, max: 4, unit: .indexed, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable],
            valueStrings: ["Flat", "40 Hz", "80 Hz", "100 Hz", "160 Hz"], dependentParameters: nil
        )
        let pModPat = AUParameterTree.createParameter(
            withIdentifier: "modeledPattern", name: "Modeled Pattern",
            address: MicModParamAddress.modeledPattern.rawValue,
            min: 0, max: 3, unit: .indexed, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable],
            valueStrings: ["Omni", "Cardioid", "Super", "Fig-8"], dependentParameters: nil
        )
        let pModProx = AUParameterTree.createParameter(
            withIdentifier: "modeledProximity", name: "Modeled Proximity",
            address: MicModParamAddress.modeledProximity.rawValue,
            min: 1.0, max: 36.0, unit: .generic, unitName: "in",
            flags: [.flag_IsReadable, .flag_IsWritable, .flag_CanRamp],
            valueStrings: nil, dependentParameters: nil
        )
        let pPresBass = AUParameterTree.createParameter(
            withIdentifier: "preserveBass", name: "Preserve Bass",
            address: MicModParamAddress.preserveBass.rawValue,
            min: 0, max: 1, unit: .boolean, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable],
            valueStrings: nil, dependentParameters: nil
        )
        let pPresTreb = AUParameterTree.createParameter(
            withIdentifier: "preserveTreble", name: "Preserve Treble",
            address: MicModParamAddress.preserveTreble.rawValue,
            min: 0, max: 1, unit: .boolean, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable],
            valueStrings: nil, dependentParameters: nil
        )
        let pTube = AUParameterTree.createParameter(
            withIdentifier: "tubeDrive", name: "Tube Saturation",
            address: MicModParamAddress.tubeDrive.rawValue,
            min: 0.0, max: 100.0, unit: .percent, unitName: "%",
            flags: [.flag_IsReadable, .flag_IsWritable, .flag_CanRamp],
            valueStrings: nil, dependentParameters: nil
        )
        let pOut = AUParameterTree.createParameter(
            withIdentifier: "outputGain", name: "Output Attenuator",
            address: MicModParamAddress.outputGain.rawValue,
            min: -24.0, max: 0.0, unit: .decibels, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable, .flag_CanRamp],
            valueStrings: nil, dependentParameters: nil
        )
        let pAuto = AUParameterTree.createParameter(
            withIdentifier: "autoGain", name: "Auto-Gain",
            address: MicModParamAddress.autoGain.rawValue,
            min: 0, max: 1, unit: .boolean, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable],
            valueStrings: nil, dependentParameters: nil
        )
        let pBypass = AUParameterTree.createParameter(
            withIdentifier: "bypass", name: "Bypass",
            address: MicModParamAddress.bypass.rawValue,
            min: 0, max: 1, unit: .boolean, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable],
            valueStrings: nil, dependentParameters: nil
        )

        let allParams = [pIn, pSrcMic, pSrcCut, pSrcPat, pSrcProx,
                         pModMic, pModCut, pModPat, pModProx,
                         pPresBass, pPresTreb, pTube, pOut, pAuto, pBypass]

        _parameterTree = AUParameterTree.createTree(withChildren: allParams)

        let adapter = kernelAdapter
        _parameterTree.implementorValueObserver = { param, value in
            adapter.setParameterWithAddress(param.address, value: value)
        }
        _parameterTree.implementorValueProvider = { param in
            adapter.valueForParameter(withAddress: param.address)
        }

        for param in allParams {
            param.value = adapter.valueForParameter(withAddress: param.address)
        }
    }

    private func setupFactoryPresets() {
        let names = [
            "Modern Rap C-800G",
            "Warm R&B U-47",
            "Silky Pop ELA M 251",
            "Bright Air C-12",
"Broadcast SM-7B",
"Vintage Soul 4038 Ribbon"
]
_factoryPresets = names.enumerated().map { idx, title in
let p = AUAudioUnitPreset()
p.number = idx
p.name = title
return p
}
_currentPreset = _factoryPresets.first
}
public override var factoryPresets: [AUAudioUnitPreset]? { _factoryPresets }
public override var currentPreset: AUAudioUnitPreset? {
get { _currentPreset }
set {
guard let preset = newValue else { return }
_currentPreset = preset
applyFactoryPreset(number: preset.number)
}
}
private func applyFactoryPreset(number: Int) {
guard let tree = _parameterTree else { return }
func updateParam(addr: MicModParamAddress, val: Float) {
tree.parameter(withAddress: addr.rawValue)?.setValue(val, originator: nil)
}
updateParam(addr: .preserveBass, val: 0)
updateParam(addr: .preserveTreble, val: 0)
updateParam(addr: .modeledLowCut, val: 1)
switch number {
case 0:
updateParam(addr: .modeledMic, val: 1)
updateParam(addr: .modeledPattern, val: 1)
updateParam(addr: .modeledProximity, val: 4.0)
updateParam(addr: .tubeDrive, val: 35.0)
case 1:
updateParam(addr: .modeledMic, val: 2)
updateParam(addr: .modeledPattern, val: 1)
updateParam(addr: .modeledProximity, val: 3.5)
updateParam(addr: .tubeDrive, val: 48.0)
case 2:
updateParam(addr: .modeledMic, val: 3)
updateParam(addr: .modeledPattern, val: 1)
updateParam(addr: .modeledProximity, val: 5.0)
updateParam(addr: .tubeDrive, val: 28.0)
case 3:
updateParam(addr: .modeledMic, val: 4)
updateParam(addr: .modeledPattern, val: 1)
updateParam(addr: .modeledProximity, val: 6.0)
updateParam(addr: .tubeDrive, val: 22.0)
case 4:
updateParam(addr: .modeledMic, val: 10)
updateParam(addr: .modeledPattern, val: 1)
updateParam(addr: .modeledProximity, val: 2.5)
updateParam(addr: .tubeDrive, val: 40.0)
case 5:
updateParam(addr: .modeledMic, val: 13)
updateParam(addr: .modeledPattern, val: 3)
updateParam(addr: .modeledProximity, val: 5.5)
updateParam(addr: .tubeDrive, val: 55.0)
default:
break
}
}
}
