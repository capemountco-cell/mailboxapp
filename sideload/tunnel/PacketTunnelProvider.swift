import NetworkExtension

/// Sideload's own connection to this iPhone, used when Sideload was
/// signed with a paid Apple developer account (Apple only allows VPNs for those).
///
/// Traffic Sideload sends to 10.7.0.1 enters this tunnel, and is
/// sent straight back into the iPhone with the two addresses swapped. To the iPhone it looks
/// like a connection from 10.7.0.1 to itself, which its install service answers. Swapping the
/// two addresses leaves every checksum unchanged, so nothing else needs rewriting.
/// Nothing leaves the phone.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    static let deviceAddress = "10.7.0.0"
    static let loopbackAddress = "10.7.0.1"

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        // The "server" address is kept out of the tunnel by iPhone, so it must not be 10.7.0.1
        // (the address Sideload talks to): use the device side, and route the whole 10.7.0.x
        // range through the tunnel, as StosVPN does.
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: Self.deviceAddress)
        let ipv4 = NEIPv4Settings(addresses: [Self.deviceAddress], subnetMasks: ["255.255.255.0"])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: Self.deviceAddress, subnetMask: "255.255.255.0")]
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
            self.packetFlow.writePackets(packets.map(Self.swapAddresses), withProtocols: protocols)
            self.readLoop()
        }
    }

    /// For an IPv4 packet: a source of 10.7.0.0 becomes 10.7.0.1, and a destination of 10.7.0.1
    /// becomes 10.7.0.0 (bytes 12–15 and 16–19). Checksums are unchanged, as the sum is the same.
    static func swapAddresses(_ packet: Data) -> Data {
        guard packet.count >= 20, let first = packet.first, first >> 4 == 4 else { return packet }
        var bytes = [UInt8](packet)
        let device: [UInt8] = [10, 7, 0, 0]
        let loopback: [UInt8] = [10, 7, 0, 1]
        if Array(bytes[12..<16]) == device { bytes.replaceSubrange(12..<16, with: loopback) }
        if Array(bytes[16..<20]) == loopback { bytes.replaceSubrange(16..<20, with: device) }
        return Data(bytes)
    }
}
