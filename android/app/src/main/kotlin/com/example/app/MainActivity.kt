package br.com.bigchefgarcom

import android.nfc.NdefRecord
import android.nfc.NfcAdapter
import android.nfc.Tag
import android.nfc.tech.Ndef
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val adaptador by lazy { NfcAdapter.getDefaultAdapter(this) }
    private var leitura: MethodChannel.Result? = null
    private var emPrimeiroPlano = false
    private val passos by lazy { CanalPassos(this) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        passos.registrar(flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "br.com.bigchefgarcom/nfc_atendimento"
        ).setMethodCallHandler { chamada, resultado ->
            when (chamada.method) {
                "ler" -> iniciarLeitura(resultado)
                "cancelar" -> {
                    encerrarLeitura()?.success(null)
                    resultado.success(null)
                }
                else -> resultado.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        passos.concluirPermissao(requestCode)
    }

    override fun onResume() {
        super.onResume()
        emPrimeiroPlano = true
    }

    override fun onPause() {
        emPrimeiroPlano = false
        encerrarLeitura()?.success(null)
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        passos.pararLeitura()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun iniciarLeitura(resultado: MethodChannel.Result) {
        val leitor = adaptador
        if (leitor == null || !leitor.isEnabled || !emPrimeiroPlano || leitura != null) {
            resultado.error("nfc_indisponivel", "Leitor NFC indisponível.", null)
            return
        }
        leitura = resultado
        try {
            leitor.enableReaderMode(this, { tag ->
                val codigo = runCatching { codigoDaTag(tag) }.getOrNull()
                runOnUiThread {
                    if (leitura === resultado) {
                        encerrarLeitura()
                        if (codigo == null) {
                            resultado.error("tag_invalida", "Tag sem código de atendimento.", null)
                        } else {
                            resultado.success(codigo)
                        }
                    }
                }
            }, NfcAdapter.FLAG_READER_NFC_A, null)
        } catch (_: RuntimeException) {
            encerrarLeitura()
            resultado.error("nfc_indisponivel", "Leitor NFC indisponível.", null)
        }
    }

    private fun encerrarLeitura(): MethodChannel.Result? {
        val pendente = leitura ?: return null
        leitura = null
        runCatching { adaptador?.disableReaderMode(this) }
        return pendente
    }

    private fun codigoDaTag(tag: Tag): String? {
        val registro = Ndef.get(tag)?.cachedNdefMessage?.records?.firstOrNull {
            it.tnf == NdefRecord.TNF_WELL_KNOWN && it.type.contentEquals(NdefRecord.RTD_TEXT)
        } ?: return null
        val payload = registro.payload
        if (payload.isEmpty()) return null
        val status = payload[0].toInt() and 0xff
        val inicio = 1 + (status and 0x3f)
        if (inicio >= payload.size) return null
        val codificacao = if ((status and 0x80) == 0) Charsets.UTF_8 else Charsets.UTF_16
        return String(payload, inicio, payload.size - inicio, codificacao).trim().ifEmpty { null }
    }
}
