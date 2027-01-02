// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OrchestrAI",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "OrchestrAI", targets: ["OrchestrAI"]),
        .executable(name: "OrchestrAIMailReader", targets: ["OrchestrAIMailReader"]),
        .executable(name: "OrchestrAIPluginReader", targets: ["OrchestrAIPluginReader"]),
        .executable(name: "OrchestrAIDockerReader", targets: ["OrchestrAIDockerReader"]),
        .executable(name: "orchestrai-eval", targets: ["OrchestrAIEval"]),
    ],
    dependencies: [
        // FoundationModels 연결은 끈다. OrchestrAI는 모델과 직접 대화한다.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", exact: "3.33.0", traits: []),
        .package(url: "https://github.com/huggingface/swift-transformers", exact: "1.4.1"),
    ],
    targets: [
        .target(name: "OrchestrAICore"),
        .target(
            name: "OrchestrAILLM",
            dependencies: [
                "OrchestrAICore",
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ]),
        .executableTarget(name: "OrchestrAI", dependencies: ["OrchestrAICore", "OrchestrAILLM"]),
        .executableTarget(name: "OrchestrAIMailReader", dependencies: ["OrchestrAICore"]),
        .executableTarget(name: "OrchestrAIPluginReader", dependencies: ["OrchestrAICore"]),
        .executableTarget(name: "OrchestrAIDockerReader", dependencies: ["OrchestrAICore"]),
        .executableTarget(name: "OrchestrAIEval", dependencies: ["OrchestrAICore", "OrchestrAILLM"]),
        .testTarget(name: "OrchestrAICoreTests", dependencies: ["OrchestrAICore"]),
    ]
)
