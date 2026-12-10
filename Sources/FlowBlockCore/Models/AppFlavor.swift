import Foundation

public enum AppEdition: String, Sendable {
    case campus
    case publicRelease
}

public enum AppFlavor {
    #if CAMPUS_EDITION
    public static let edition: AppEdition = .campus
    public static let displayName: String = "FlowBlock 校内版"
    public static let defaultManageBacSchoolURL: String = "https://sdgj.managebac.cn"
    public static let defaultAcademicPortalURL: String = "https://student.hyqzedu.com/"
    #else
    public static let edition: AppEdition = .publicRelease
    public static let displayName: String = "FlowBlock"
    public static let defaultManageBacSchoolURL: String = ""
    public static let defaultAcademicPortalURL: String = ""
    #endif
}
