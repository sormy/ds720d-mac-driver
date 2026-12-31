import Foundation

enum ScannerState: String {
    case idle = "Idle"
    case processing = "Processing"
    case stopped = "Stopped"
}

private let namespaces = """
    xmlns:scan="http://schemas.hp.com/imaging/escl/2011/05/03" \
    xmlns:pwg="http://www.pwg.org/schemas/2010/12/sm"
    """
private let version = "2.63"

extension ScannerDescription {
    private static let minimumSide = 16

    var capabilitiesXML: String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <scan:ScannerCapabilities \(namespaces)>
        <pwg:Version>\(version)</pwg:Version>
        <pwg:MakeAndModel>\(name)</pwg:MakeAndModel>
        <pwg:SerialNumber>\(serialNumber)</pwg:SerialNumber>
        <scan:UUID>\(id.uuidString.lowercased())</scan:UUID>
        <scan:Adf>
        \(inputCapabilities("AdfSimplexInputCaps", maxHeight: maxArea.height))
        \(inputCapabilities("AdfDuplexInputCaps", maxHeight: maxDuplexHeight))
        <scan:FeederCapacity>1</scan:FeederCapacity>
        <scan:AdfOptions>
        <scan:AdfOption>DetectPaperLoaded</scan:AdfOption>
        <scan:AdfOption>Duplex</scan:AdfOption>
        </scan:AdfOptions>
        </scan:Adf>
        </scan:ScannerCapabilities>
        """
    }

    private func inputCapabilities(_ element: String, maxHeight: Int) -> String {
        """
        <scan:\(element)>
        <scan:MinWidth>\(Self.minimumSide)</scan:MinWidth>
        <scan:MaxWidth>\(maxArea.width)</scan:MaxWidth>
        <scan:MinHeight>\(Self.minimumSide)</scan:MinHeight>
        <scan:MaxHeight>\(maxHeight)</scan:MaxHeight>
        <scan:MaxScanRegions>1</scan:MaxScanRegions>
        <scan:SettingProfiles>
        <scan:SettingProfile>
        <scan:ColorModes>\(elements("scan:ColorMode", ColorMode.allCases.map(\.rawValue)))</scan:ColorModes>
        <scan:DocumentFormats>
        \(elements("pwg:DocumentFormat", DocumentFormat.allCases.map(\.rawValue)))
        \(elements("scan:DocumentFormatExt", DocumentFormat.allCases.map(\.rawValue)))
        </scan:DocumentFormats>
        <scan:SupportedResolutions>
        <scan:DiscreteResolutions>
        \(resolutions.map(discreteResolution).joined(separator: "\n"))
        </scan:DiscreteResolutions>
        </scan:SupportedResolutions>
        </scan:SettingProfile>
        </scan:SettingProfiles>
        </scan:\(element)>
        """
    }

    private func discreteResolution(_ resolution: Int) -> String {
        """
        <scan:DiscreteResolution>\
        <scan:XResolution>\(resolution)</scan:XResolution>\
        <scan:YResolution>\(resolution)</scan:YResolution>\
        </scan:DiscreteResolution>
        """
    }

    private func elements(_ name: String, _ values: [String]) -> String {
        values.map { "<\(name)>\($0)</\(name)>" }.joined()
    }
}

struct JobStatus {
    enum State: String {
        case processing = "Processing"
        case completed = "Completed"
    }

    let uri: String
    let id: String
    let state: State
    let pagesDelivered: Int
    let pagesWaiting: Int

    fileprivate var xml: String {
        """
        <scan:JobInfo>
        <pwg:JobUri>\(uri)</pwg:JobUri>
        <pwg:JobUuid>\(id)</pwg:JobUuid>
        <pwg:ImagesCompleted>\(pagesDelivered)</pwg:ImagesCompleted>
        <pwg:ImagesToTransfer>\(pagesWaiting)</pwg:ImagesToTransfer>
        <pwg:JobState>\(state.rawValue)</pwg:JobState>
        </scan:JobInfo>
        """
    }
}

func statusXML(_ state: ScannerState, feeder: FeederState, jobs: [JobStatus]) -> String {
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <scan:ScannerStatus \(namespaces)>
    <pwg:Version>\(version)</pwg:Version>
    <pwg:State>\(state.rawValue)</pwg:State>
    <scan:AdfState>\(feeder.rawValue)</scan:AdfState>
    <scan:Jobs>
    \(jobs.map(\.xml).joined(separator: "\n"))
    </scan:Jobs>
    </scan:ScannerStatus>
    """
}
