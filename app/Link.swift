// Carries Link messages between this Mac's server and the other Mac's. It does not look inside them: server.pl decides.
// Only the network cable is used, for searching, for being found and for connecting. Wi-Fi is never used: it drops out too
// often for a service. The other Mac is found by name (Bonjour), so it does not matter when its IP address changes. The Link code is the encryption key: without it,
// nobody on the network can connect. After Unlink the server keeps this on with the last code, so the two can pair again.
//
// Searching stops after a while (searchSeconds) and the dashboard says so, with "Try again" and "Use IP address". A Mac that
// has stopped still answers, so whichever Mac is opened later, or tries again, finds the other one.
import AppKit
import CryptoKit
import Network

final class Link {
    private struct Settings: Equatable { var on = false, code = "", node = "" }

    private let exchange: URL
    private let log: (String) -> Void
    private let queue = DispatchQueue.main
    private var settings = Settings()
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var dialing: NWConnection?
    private var others: [NWBrowser.Result] = []
    private var tries = 0
    private var otherName = ""
    private var problem = ""
    private var heard = Date.distantPast
    private var sent = Date.distantPast
    private var sentKey = ""
    private var waiting: [Data] = []      // messages from the other Mac for the server
    private var asking = false
    private var wired = false             // a network cable is plugged in and working
    private let cable = NWPathMonitor(requiredInterfaceType: .wiredEthernet)
    // Only for tests: two copies on one Mac, which may have no cable
    private let anyNetwork = ProcessInfo.processInfo.environment["PROPRE_LINK_ANY_NETWORK"] == "1"
    private let searchSeconds = Double(ProcessInfo.processInfo.environment["PROPRE_LINK_SEARCH_SECONDS"] ?? "") ?? 20
    private var searchStart: Date?        // nil: not searching
    private var gaveUp = false
    private var attempt = -1              // goes up each time somebody presses Pair or Try again
    private var host = ""                 // typed in by hand, used as well as searching by name
    private let port = NWEndpoint.Port(ProcessInfo.processInfo.environment["PROPRE_LINK_PORT"] ?? "") ?? 47220
    private var portTaken = false
    private let noCable = "The network cable is not plugged in. Link uses only the cable to the router, not Wi-Fi."
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        return URLSession(configuration: config)
    }()

    init(server: URL, log: @escaping (String) -> Void) {
        exchange = server.appendingPathComponent("api/link/exchange")
        self.log = log
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        let slow = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.dial() }
        RunLoop.main.add(slow, forMode: .common)
        wired = anyNetwork
        if !anyNetwork {
            cable.pathUpdateHandler = { [weak self] path in self?.cableChanged(path.status == .satisfied) }
            cable.start(queue: queue)
        }
    }

    // Plugged in: start looking afresh. Unplugged: stop at once, and never go on over Wi-Fi.
    private func cableChanged(_ now: Bool) {
        guard now != wired else { return }
        wired = now
        log("Link: network cable \(now ? "connected" : "not connected")")
        restart()
    }

    // MARK: Talking to this Mac's server

    private func tick() {
        if connection != nil, Date().timeIntervalSince(heard) > 4 { drop("The other Mac stopped answering.") }
        guard !asking else { return }
        asking = true
        let ready = connection != nil
        let beat = ready && Date().timeIntervalSince(sent) > 1
        var body: [String: Any] = ["beat": beat, "key": sentKey, "status": [
            "connected": ready, "name": otherName, "problem": wired ? problem : noCable, "wired": wired,
            "searching": searchStart != nil, "gave_up": gaveUp, "address": address(),
        ]]
        if !waiting.isEmpty, let message = try? JSONSerialization.jsonObject(with: waiting.removeFirst()) { body["message"] = message }
        var request = URLRequest(url: exchange)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        session.dataTask(with: request) { [weak self] data, _, _ in
            let answer = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            self?.queue.async {
                guard let self = self else { return }
                self.asking = false
                guard let answer = answer, let on = answer["on"] as? Bool else { return }
                self.use(Settings(on: on, code: answer["code"] as? String ?? "", node: answer["node"] as? String ?? ""))
                let attempt = answer["attempt"] as? Int ?? 0, host = answer["host"] as? String ?? ""
                if attempt != self.attempt || host != self.host {
                    (self.attempt, self.host) = (attempt, host)
                    if self.connection == nil { self.search() }
                }
                if let message = answer["message"], let connection = self.connection {
                    self.sentKey = answer["key"] as? String ?? ""
                    self.sent = Date()
                    self.send(message, on: connection)
                }
                if !self.waiting.isEmpty { self.tick() }   // straight on with the next one
            }
        }.resume()
    }

    private func use(_ new: Settings) {
        guard new != settings else { return }
        settings = new
        restart()
    }

    private func restart() {
        listener?.cancel(); browser?.cancel(); connection?.cancel(); dialing?.cancel()
        listener = nil; browser = nil; connection = nil; dialing = nil
        others = []; otherName = ""; problem = ""; waiting = []
        if settings.on && wired { listen() }
        search()
    }

    // Looks for the other Mac from now on, for searchSeconds
    private func search() {
        browser?.cancel(); browser = nil
        others = []; tries = 0; gaveUp = false; problem = ""
        searchStart = settings.on && wired ? Date() : nil
        if searchStart != nil { browse(); dial() }
    }

    private func stopSearching(gaveUp: Bool) {
        searchStart = nil
        self.gaveUp = gaveUp
        browser?.cancel(); browser = nil
        if gaveUp { dialing?.cancel(); dialing = nil; log("Link: stopped searching, the other Mac was not found") }
    }

    // This Mac's own address on the cable, to type in on the other Mac
    private func address() -> String {
        let names = Set(cable.currentPath.availableInterfaces.filter { $0.type == .wiredEthernet }.map(\.name))
        var list: UnsafeMutablePointer<ifaddrs>?
        guard !names.isEmpty, getifaddrs(&list) == 0 else { return "" }
        defer { freeifaddrs(list) }
        for item in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let entry = item?.pointee, let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  names.contains(String(cString: entry.ifa_name)) else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 { return String(cString: text) }
        }
        return ""
    }

    // MARK: Finding the other Mac

    private func parameters() -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let key = Data(SHA256.hash(data: Data("propre-link:\(settings.code)".utf8)))
        let dispatch = { (data: Data) in data.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData }
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions, dispatch(key), dispatch(Data("propre".utf8)))
        sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions,
            tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_max_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 3
        let parameters = NWParameters(tls: tls, tcp: tcp)
        return cableOnly(parameters)
    }

    private func cableOnly(_ parameters: NWParameters) -> NWParameters {
        guard !anyNetwork else { return parameters }
        parameters.requiredInterfaceType = .wiredEthernet
        parameters.prohibitedInterfaceTypes = [.wifi, .cellular]
        parameters.includePeerToPeer = false
        return parameters
    }

    private func listen() {
        do {
            let parameters = parameters()
            parameters.allowLocalEndpointReuse = true
            // Always the same port, so an IP address is all there is to type
            let listener = try NWListener(using: parameters, on: portTaken ? .any : port)
            let record = NWTXTRecord(["name": Host.current().localizedName ?? "Mac"])
            listener.service = NWListener.Service(name: settings.node, type: "_propre._tcp", txtRecord: record)
            listener.newConnectionHandler = { [weak self] in self?.open($0) }
            listener.stateUpdateHandler = { [weak self] state in
                guard case .failed(let error) = state, let self = self, self.settings.on else { return }
                self.log("Link could not listen: \(error)")
                if case .posix(.EADDRINUSE) = error { self.portTaken = true }
                self.queue.asyncAfter(deadline: .now() + 2) { if self.listener === listener { self.listen() } }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch { log("Link could not listen: \(error)") }
    }

    private func browse() {
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_propre._tcp", domain: nil), using: cableOnly(NWParameters()))
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self = self else { return }
            // After a quick restart macOS may announce this Mac as "name (2)", which is still this Mac
            self.others = results.filter { !self.node(of: $0).hasPrefix(self.settings.node) }
            self.dial()
        }
        browser.stateUpdateHandler = { [weak self] state in
            guard let self = self, self.browser === browser else { return }
            switch state {
            case .waiting(let error), .failed(let error):
                self.log("Link cannot search the network: \(error)")
                self.problem = "macOS is not letting ProPre2.0 look for the other Mac. Turn it on in System Settings > Privacy & Security > Local Network."
                if case .failed = state { self.queue.asyncAfter(deadline: .now() + 2) { if self.browser === browser { self.browse() } } }
            case .ready: self.problem = ""
            default: break
            }
        }
        self.browser = browser
        browser.start(queue: queue)
    }

    private func node(of result: NWBrowser.Result) -> String {
        if case .service(let name, _, _, _) = result.endpoint { return name }
        return ""
    }

    // The Mac with the lower id connects, so two connections do not cross. The other one only does after a few seconds,
    // because the first may have stopped searching. An address typed in by hand is tried in turn with the names found.
    private func dial() {
        guard settings.on, connection == nil, let start = searchStart else { return }
        let time = Date().timeIntervalSince(start)
        if time > searchSeconds { stopSearching(gaveUp: true); return }
        guard dialing == nil else { return }
        var targets = others.filter { settings.node < node(of: $0) || time > min(5, searchSeconds / 3) }.map(\.endpoint)
        if !host.isEmpty {
            let parts = host.split(separator: ":")
            targets.append(.hostPort(host: NWEndpoint.Host(String(parts[0])), port: parts.count > 1 ? NWEndpoint.Port(String(parts[1])) ?? port : port))
        }
        guard !targets.isEmpty else { return }
        let attempt = NWConnection(to: targets[tries % targets.count], using: parameters())
        tries += 1
        dialing = attempt
        open(attempt)
        queue.asyncAfter(deadline: .now() + 3) { [weak self] in
            if self?.dialing === attempt { attempt.cancel(); self?.dialing = nil }
        }
    }

    // MARK: The connection

    private func open(_ new: NWConnection) {
        new.stateUpdateHandler = { [weak self, weak new] state in
            guard let self = self, let new = new else { return }
            switch state {
            case .ready:
                if self.dialing === new { self.dialing = nil }
                if !self.anyNetwork, new.currentPath?.usesInterfaceType(.wifi) == true {   // never over Wi-Fi
                    self.log("Link: refused a connection that is not on the cable")
                    new.cancel()
                    return
                }
                if self.connection !== new { self.connection?.cancel() }   // an older one is a leftover from before a dropout
                self.connection = new
                self.heard = Date(); self.sent = .distantPast; self.sentKey = ""; self.problem = ""; self.tries = 0
                self.stopSearching(gaveUp: false)
                self.log("Link connected (\(new.endpoint))")
                self.send(["hello": self.settings.node, "name": Host.current().localizedName ?? "Mac"], on: new)
                self.receive(on: new)
            case .waiting(let error), .failed(let error):
                if self.connection === new { self.drop("The connection to the other Mac was lost.") }
                if self.dialing === new { self.dialing = nil }
                if case .tls = error { self.problem = "Found another ProPre2.0, but its Link code is different." }
                new.cancel()
            case .cancelled:
                if self.connection === new { self.drop("The connection to the other Mac was lost.") }
            default: break
            }
        }
        new.start(queue: queue)
    }

    private func drop(_ why: String) {
        log("Link: \(why)")
        let old = connection
        connection = nil
        waiting = []
        old?.cancel()
        search()
        problem = why + " Both Macs carry on by themselves until it is back."
    }

    // Each message is its length in 4 bytes, then JSON
    private func send(_ message: Any, on connection: NWConnection) {
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
        var length = UInt32(data.count).bigEndian
        connection.send(content: Data(bytes: &length, count: 4) + data, completion: .contentProcessed { _ in })
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] head, _, _, error in
            guard let self = self, let head = head, head.count == 4, error == nil else { connection.cancel(); return }
            let length = head.reduce(0) { $0 << 8 | Int($1) }
            guard length > 0, length < 900_000 else { connection.cancel(); return }
            connection.receive(minimumIncompleteLength: length, maximumLength: length) { [weak self] data, _, _, error in
                guard let self = self, let data = data, data.count == length, error == nil else { connection.cancel(); return }
                if self.connection === connection {
                    self.heard = Date()
                    if let hello = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], hello["hello"] != nil {
                        if hello["hello"] as? String == self.settings.node {   // this Mac itself
                            self.log("Link: ignored a connection to this same Mac")
                            self.connection = nil
                            connection.cancel()
                            if self.searchStart == nil { self.searchStart = Date(); self.browse() }
                            return
                        }
                        self.otherName = hello["name"] as? String ?? "the other Mac"
                    } else {
                        self.waiting = [data]   // each message holds everything, so only the newest matters
                        self.tick()
                    }
                }
                self.receive(on: connection)
            }
        }
    }
}
