import Foundation
import CoreModels

/// Turns a response into a value: checks the status first, then decodes.
enum ResponseMapper {
    static func decode<DTO: Decodable>(_ type: DTO.Type, from data: Data, _ response: HTTPURLResponse,
                                       success: Int = 200) throws(LoadError) -> DTO {
        guard response.statusCode == success else { throw LoadError(status: response.statusCode) }
        do {
            return try GroceryJSON.decoder().decode(DTO.self, from: data)
        } catch {
            throw .invalidData
        }
    }
}
