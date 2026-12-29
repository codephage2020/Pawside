import AppKit
import UniformTypeIdentifiers

struct PetFailure: LocalizedError {
    let message:String
    init(_ message:String){self.message=message}
    var errorDescription:String? {message}
}

struct PetRecord:Codable,Equatable {
    let id:String,name:String,dog:Bool
    static let example=PetRecord(id:"",name:"",dog:false)
    static let gecko=PetRecord(id:"",name:"",dog:false)
    static let hasExample=false
    static let hasGecko=false
    var isGecko:Bool { false }
    var isBundled:Bool { false }
    var speciesTitle:String { dog ? "狗狗" : "猫咪" }
    var symbol:String { dog ? "dog.fill" : "cat.fill" }
    // The smoke test must never enumerate the owner's voices or other data.
    static let testing = CommandLine.arguments.contains("--check")
    static let library:URL = {
        if testing {
            return FileManager.default.temporaryDirectory.appendingPathComponent("PawCheck-"+UUID().uuidString,isDirectory:true)
        }
        return FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("爪爪",isDirectory:true)
    }()
    static var root:URL {library.appendingPathComponent("Pets",isDirectory:true)}
    var folder:URL { Self.root.appendingPathComponent(id) }
    var actor:Pet { dog ? .bai:.liu }
    func sheets() throws -> [Data] { throw PetFailure("此版本仅包含内置伙伴。") }
    func thumbnail() throws -> CGImage? { nil }
    func renamed(_ newName: String) throws -> PetRecord { throw PetFailure("此版本仅包含内置伙伴。") }
    static func list()->[Self] { [] }
}

final class PhotoPet {
    static var current:PhotoPet?
    static var slots=[Pet:PhotoPet]()
    static func custom(for pet:Pet)->PhotoPet? { nil }
    var hasInbetweens: Bool { false }
    func inbetween(_ index: Int, plain: Bool) -> CGImage? { nil }
    let record:PetRecord
    let frames:[CGImage]
    init(_ record:PetRecord, sheets:[Data]) throws {
        self.record=record
        self.frames=[]
        throw PetFailure("此版本仅包含内置伙伴。")
    }
    func frame(_ i:Int)->CGImage { frames[i] }
}
