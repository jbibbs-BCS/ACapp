@preconcurrency import Foundation
import Combine

@MainActor
final class APDetailViewModel: ObservableObject {
    @Published private(set) var detailState:  LoadState<AccessPoint>     = .idle
    @Published private(set) var radiosState:  LoadState<[Radio]>         = .idle
    @Published private(set) var clientsState: LoadState<[CentralClient]> = .idle
    /// The site this AP is at, once found.
    @Published private(set) var site: Site?
    @Published var actionError: APIError?   = nil
    @Published var actionNotice: String?    = nil
    @Published var showingRebootConfirm     = false
    @Published var showingBlinkConfirm      = false

    let ap: AccessPoint
    private let client: CentralAPIClientProtocol

    init(ap: AccessPoint, apiClient: CentralAPIClientProtocol) {
        self.ap     = ap
        self.client = apiClient
    }

    /// Runs each time the screen appears: shows a spinner only when there is nothing to show yet.
    func load() async {
        if detailState.value == nil  { detailState  = .loading }
        if radiosState.value == nil  { radiosState  = .loading }
        if clientsState.value == nil { clientsState = .loading }
        await fetch(quietly: true)
    }

    func refresh() async {
        client.expireCache(containing: ap.serial)
        await fetch(quietly: false)
    }

    /// Apart from the rest, which doesn't wait for it: the page only loses a link without it.
    func loadSite() async {
        guard site == nil, let name = ap.siteName else { return }
        site = try? await client.fetchSiteHealth().first { $0.name == name }
    }

    /// `quietly` only matters for tabs that already have data; the others always show the error.
    private func fetch(quietly: Bool) async {
        // Load detail + radios together; clients separately so rate-limiting
        // on the paginated client fetch never breaks the Overview/Radios tabs.
        async let detailTask = client.fetchAPDetail(serial: ap.serial)
        async let radiosTask = client.fetchAPRadios(serial: ap.serial)
        do {
            let (d, r) = try await (detailTask, radiosTask)
            detailState = .loaded(d)
            radiosState = .loaded(r)
        } catch let error as APIError {
            failAll(error, quietly: quietly)
            return
        } catch {
            failAll(.networkError, quietly: quietly)
            return
        }
        do {
            let c = try await client.fetchAPClients(serial: ap.serial, limit: 100, next: nil)
            clientsState = .loaded(c.items)
        } catch let error as APIError {
            clientsState.fail(error, quietly: quietly)
        } catch {
            clientsState.fail(.networkError, quietly: quietly)
        }
    }

    private func failAll(_ error: APIError, quietly: Bool) {
        detailState.fail(error, quietly: quietly)
        radiosState.fail(error, quietly: quietly)
        clientsState.fail(error, quietly: quietly)
    }

    func rebootAP() async {
        do {
            try await client.rebootAP(serial: ap.serial)
            actionNotice = "Central accepted the reboot. \(ap.name) should go offline shortly and then come back."
        } catch let error as APIError {
            actionError = error
        } catch {
            actionError = .networkError
        }
    }

    func blinkLED() async {
        do {
            try await client.blinkAPLED(serial: ap.serial)
            actionNotice = "Central accepted the request. The LED on \(ap.name) should start blinking shortly."
        } catch let error as APIError {
            actionError = error
        } catch {
            actionError = .networkError
        }
    }
}
