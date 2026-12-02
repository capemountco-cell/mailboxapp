import NetworkExtension

/// Sideload's own connection to this iPhone, used instead of LocalDevVPN when Sideload was
/// signed with a paid Apple developer account (Apple only allows VPNs for those).
///
/// It does what LocalDevVPN does: traffic Sideload sends to 10.7.0.1 enters this tunnel, and is
/// sent straight back into the iPhone with the two addresses swapped. To the iPhone it looks
/// like a connection from 10.7.0.1 to itself, which its install service answers. Swapping the
/// two addresses leaves every checksum unchanged, so nothing else needs rewriting.
/// Nothing leaves the phone.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    static let deviceAddress = "10.7.0.0"
    static let loopbackAddress = "10.7.0.1"

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: Self.loopbackAddress)
        let ipv4 = NEIPv4Settings(addresses: [Self.deviceAddress], subnetMasks: ["255.255.255.0"])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: Self.loopbackAddress, subnetMask: "255.255.255.255")]
        settings.ipv4Settings = ipv4
        settings.mtu = 1500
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

    /// Swaps the source and destination of an IPv4 packet (bytes 12–15 and 16–19).
    static func swapAddresses(_ packet: Data) -> Data {
        guard packet.count >= 20, let first = packet.first, first >> 4 == 4 else { return packet }
        var bytes = [UInt8](packet)
        for i in 12..<16 { bytes.swapAt(i, i + 4) }
        return Data(bytes)
    }
}
