enum LoadState<T> {
    case idle
    case loading
    case loaded(T)
    case error(APIError)

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }

    var value: T? {
        if case .loaded(let v) = self { return v }
        return nil
    }

    var error: APIError? {
        if case .error(let e) = self { return e }
        return nil
    }
}

extension LoadState {
    /// Records a failure. A quiet reload keeps loaded data through a passing problem, but
    /// still shows errors the user has to act on, such as rejected credentials.
    mutating func fail(_ error: APIError, quietly: Bool = false) {
        if quietly, value != nil, error.isTransient { return }
        self = .error(error)
    }
}
