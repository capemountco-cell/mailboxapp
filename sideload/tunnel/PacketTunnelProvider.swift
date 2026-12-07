import NetworkExtension

/// Sideload's own connection to this iPhone, used when Sideload was
/// signed with a paid Apple developer account (Apple only allows VPNs for those).
///
/// Traffic Sideload sends to the "peer" address enters this tunnel, and is sent straight back
/// into the iPhone with the two addresses swapped. To the iPhone it looks like a connection from
/// the peer to itself, which its install service answers. Swapping the two addresses leaves every
/// checksum unchanged, so nothing else needs rewriting. Nothing leaves the phone.
///
/// From iOS 26.4 the install service only accepts connections from inside the Wi-Fi network, so
/// the app passes two spare addresses from that network (TunnelDeviceIP, TunnelFakeIP). Each gets
/// a /32 of its own, so the tunnel never claims the rest of the Wi-Fi network.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private var device: [UInt8] = [10, 7, 0, 0]
    private var peer: [UInt8] = [10, 7, 0, 1]

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        let deviceText = (options?["TunnelDeviceIP"] as? String) ?? "10.7.0.0"
        let peerText = (options?["TunnelFakeIP"] as? String) ?? "10.7.0.1"
        device = Self.bytes(deviceText) ?? device
        peer = Self.bytes(peerText) ?? peer

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: deviceText)
        let ipv4 = NEIPv4Settings(addresses: [deviceText], subnetMasks: ["255.255.255.255"])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: peerText, subnetMask: "255.255.255.255")]
        ipv4.excludedRoutes = [.default()]
        settings.ipv4Settings = ipv4
        setTunnelNetworkSettings(settings) { [weak self] error in
            completionHandler(error)
            if error == nil { self?.readLoop() }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    private func readLoop() {
        packetFlow.readPackets { [weak self] packets, protocols in
            guard let self else { return }
            let device = self.device, peer = self.peer
            self.packetFlow.writePackets(packets.map { Self.swap($0, device: device, peer: peer) }, withProtocols: protocols)
            self.readLoop()
        }
    }

    /// For an IPv4 packet: a source of `device` becomes `peer`, and a destination of `peer`
    /// becomes `device` (bytes 12–15 and 16–19). Checksums are unchanged, as the sum is the same.
    static func swap(_ packet: Data, device: [UInt8], peer: [UInt8]) -> Data {
        guard packet.count >= 20, let first = packet.first, first >> 4 == 4 else { return packet }
        var bytes = [UInt8](packet)
        if Array(bytes[12..<16]) == device { bytes.replaceSubrange(12..<16, with: peer) }
        if Array(bytes[16..<20]) == peer { bytes.replaceSubrange(16..<20, with: device) }
        return Data(bytes)
    }

    private static func bytes(_ text: String) -> [UInt8]? {
        let parts = text.split(separator: ".").compactMap { UInt8($0) }
        return parts.count == 4 ? parts : nil
    }
}
