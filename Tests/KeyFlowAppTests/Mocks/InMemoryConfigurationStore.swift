import KeyFlowCore

/// A configuration store that never touches the file system, so tests cannot
/// read or overwrite the developer's real configuration.
actor InMemoryConfigurationStore: ConfigurationStoring {
    private var configuration: KeyFlowConfiguration
    private(set) var savedConfigurations: [KeyFlowConfiguration] = []

    init(configuration: KeyFlowConfiguration = KeyFlowConfiguration()) {
        self.configuration = configuration
    }

    func load() async throws -> KeyFlowConfiguration { configuration }

    func save(_ configuration: KeyFlowConfiguration) async throws {
        self.configuration = configuration
        savedConfigurations.append(configuration)
    }
}
