import Foundation

enum APIError: Error, Equatable {
    case unauthorized
    case forbidden
    case rateLimited
    case serverError(Int)
    /// Central refused or failed an action and said why.
    case actionFailed(String)
    case networkError
    case decodingError
    case sessionExpired
    case invalidRequest
    case unknown(String)

    /// Likely to pass on its own, so data already on screen is still worth showing.
    var isTransient: Bool {
        switch self {
        case .networkError, .rateLimited, .serverError: return true
        default: return false
        }
    }

    var userMessage: String {
        switch self {
        case .unauthorized:
            return "Authentication failed — verify your Client ID and Secret in Settings."
        case .sessionExpired:
            return "Session expired — please re-authenticate in Settings."
        case .forbidden:
            return "Your account doesn't have permission to view this."
        case .rateLimited:
            return "Too many requests. Please wait a moment and try again."
        case .serverError(let code):
            return "Server error (\(code)). Please try again."
        case .actionFailed(let message):
            return message
        case .networkError:
            return "No network connection."
        case .decodingError:
            return "Unexpected response format."
        case .invalidRequest:
            return "Couldn't build a valid request."
        case .unknown(let message):
            return "An unexpected error occurred: \(message)"
        }
    }
}
