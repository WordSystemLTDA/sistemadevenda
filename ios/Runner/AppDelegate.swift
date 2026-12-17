import CoreMotion
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var canalSincronizacao: FlutterMethodChannel?
  private var canalPassos: FlutterMethodChannel?
  private let pedometro = CMPedometer()
  private var envios: [Int: UIBackgroundTaskIdentifier] = [:]
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registrarCanalPassos(engineBridge.applicationRegistrar.messenger())
    let canal = FlutterMethodChannel(
      name: "bigchef/sincronizacao",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    canalSincronizacao = canal
    canal.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "iniciarEnvio":
        var tarefa = UIBackgroundTaskIdentifier.invalid
        tarefa = UIApplication.shared.beginBackgroundTask(withName: "Enviar pedidos") { [weak self] in
          self?.concluirEnvio(tarefa.rawValue)
        }
        if tarefa == .invalid {
          result(nil)
        } else {
          self.envios[tarefa.rawValue] = tarefa
          result(tarefa.rawValue)
        }
      case "concluirEnvio":
        if let id = call.arguments as? Int { self.concluirEnvio(id) }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func registrarCanalPassos(_ messenger: FlutterBinaryMessenger) {
    FlutterEventChannel(name: "bigchef/passos/ao_vivo", binaryMessenger: messenger)
      .setStreamHandler(PassosAoVivo())
    let canal = FlutterMethodChannel(name: "bigchef/passos", binaryMessenger: messenger)
    canalPassos = canal
    canal.setMethodCallHandler { [weak self] chamada, resultado in
      guard let self = self else { resultado(nil); return }
      switch chamada.method {
      case "diretorio":
        do {
          var pasta = try FileManager.default.url(for: .applicationSupportDirectory,
              in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Passos", isDirectory: true)
          try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
          var atributos = URLResourceValues()
          atributos.isExcludedFromBackup = true
          try pasta.setResourceValues(atributos)
          resultado(pasta.path)
        } catch {
          resultado(FlutterError(code: "armazenamento", message: nil, details: nil))
        }
      case "estado":
        resultado(self.estadoPassos())
      case "ativar":
        if self.estadoPassos() != "autorizar" { resultado(self.estadoPassos()); return }
        let agora = Date()
        self.pedometro.queryPedometerData(from: agora.addingTimeInterval(-60), to: agora) { _, _ in
          DispatchQueue.main.async { resultado(self.estadoPassos()) }
        }
      case "consultar":
        guard self.estadoPassos() == "pronto",
              let argumentos = chamada.arguments as? [String: NSNumber] else { resultado(nil); return }
        guard let inicio = argumentos["inicio"], let fim = argumentos["fim"],
              fim.int64Value > inicio.int64Value else { resultado(nil); return }
        self.pedometro.queryPedometerData(
          from: Date(timeIntervalSince1970: inicio.doubleValue / 1000),
          to: Date(timeIntervalSince1970: fim.doubleValue / 1000)
        ) { dados, _ in
          DispatchQueue.main.async { resultado(dados?.numberOfSteps) }
        }
      case "ajustes":
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        resultado(nil)
      default:
        resultado(FlutterMethodNotImplemented)
      }
    }
  }

  private func estadoPassos() -> String {
    let autorizacao = CMPedometer.authorizationStatus()
    if autorizacao == .denied || autorizacao == .restricted { return "negado" }
    guard CMPedometer.isStepCountingAvailable() else { return "semSuporte" }
    switch autorizacao {
    case .authorized: return "pronto"
    case .notDetermined: return "autorizar"
    case .denied, .restricted: return "negado"
    @unknown default: return "indisponivel"
    }
  }

  private func concluirEnvio(_ id: Int) {
    guard let tarefa = envios.removeValue(forKey: id) else { return }
    UIApplication.shared.endBackgroundTask(tarefa)
  }
}

// A consulta de histórico usa outro CMPedometer e pode ocorrer durante a caminhada.
private final class PassosAoVivo: NSObject, FlutterStreamHandler {
  private var pedometro: CMPedometer?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    parar()
    guard CMPedometer.isStepCountingAvailable(),
          CMPedometer.authorizationStatus() == .authorized,
          let dados = arguments as? [String: NSNumber],
          let inicio = dados["inicio"] else {
      events(FlutterEndOfEventStream)
      return nil
    }
    let sensor = CMPedometer()
    pedometro = sensor
    let desde = Date(timeIntervalSince1970: inicio.doubleValue / 1000)
    sensor.startUpdates(from: desde) { [weak self, weak sensor] leitura, erro in
      DispatchQueue.main.async {
        guard let self = self, let sensor = sensor, self.pedometro === sensor else { return }
        if let passos = leitura?.numberOfSteps {
          events(passos)
        } else if erro != nil {
          self.parar()
          events(FlutterEndOfEventStream)
        }
      }
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    parar()
    return nil
  }

  private func parar() {
    pedometro?.stopUpdates()
    pedometro = nil
  }

  deinit { parar() }
}
