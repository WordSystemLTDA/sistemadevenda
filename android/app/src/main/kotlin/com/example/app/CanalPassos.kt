package br.com.bigchefgarcom

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.fitness.FitnessLocal
import com.google.android.gms.fitness.LocalRecordingClient
import com.google.android.gms.fitness.data.LocalDataType
import com.google.android.gms.fitness.data.LocalField
import com.google.android.gms.fitness.request.LocalDataReadRequest
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit

internal class CanalPassos(private val activity: MainActivity) {
    private val contador = LocalDataType.TYPE_STEP_COUNT_DELTA
    private val cliente by lazy { FitnessLocal.getLocalRecordingClient(activity) }
    private val preferencias by lazy { activity.getPreferences(0) }
    private var solicitacao: MethodChannel.Result? = null
    private val codigoPermissao = 21041
    private val permissao = Manifest.permission.ACTIVITY_RECOGNITION

    fun registrar(messenger: BinaryMessenger) {
        MethodChannel(messenger, "bigchef/passos").setMethodCallHandler { chamada, resultado ->
            when (chamada.method) {
                "diretorio" -> resultado.success(activity.noBackupFilesDir.absolutePath)
                "estado" -> resultado.success(estado())
                "ativar" -> ativar(resultado)
                "consultar" -> consultar(
                    chamada.argument<Number>("inicio")?.toLong(),
                    chamada.argument<Number>("fim")?.toLong(),
                    resultado
                )
                "ajustes" -> {
                    activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", activity.packageName, null)))
                    resultado.success(null)
                }
                "servicosGoogle" -> {
                    val dialogo = GoogleApiAvailability.getInstance()
                        .getErrorDialog(activity, estadoGooglePlay(), codigoPermissao + 1)
                    dialogo?.show()
                    resultado.success(dialogo != null)
                }
                else -> resultado.notImplemented()
            }
        }
    }

    private fun estado(): String {
        val sensores = activity.getSystemService(SensorManager::class.java)
        if (sensores?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER) == null &&
            sensores?.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR) == null) return "semSuporte"

        val servicos = estadoGooglePlay()
        if (servicos != ConnectionResult.SUCCESS) {
            return if (GoogleApiAvailability.getInstance().isUserResolvableError(servicos))
                "servicosGoogle" else "indisponivel"
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            activity.checkSelfPermission(permissao) == PackageManager.PERMISSION_GRANTED) {
            return "pronto"
        }
        return if (preferencias.getBoolean("passos_permissao_solicitada", false) &&
            !activity.shouldShowRequestPermissionRationale(permissao)) "negado" else "autorizar"
    }

    private fun estadoGooglePlay() = GoogleApiAvailability.getInstance()
        .isGooglePlayServicesAvailable(activity, LocalRecordingClient.LOCAL_RECORDING_CLIENT_MIN_VERSION_CODE)

    private fun ativar(resultado: MethodChannel.Result) {
        when (val atual = estado()) {
            "pronto" -> assinar(resultado)
            "autorizar" -> {
                if (solicitacao != null) {
                    resultado.success("autorizar")
                    return
                }
                solicitacao = resultado
                activity.requestPermissions(arrayOf(permissao), codigoPermissao)
            }
            else -> resultado.success(atual)
        }
    }

    fun concluirPermissao(codigo: Int) {
        if (codigo != codigoPermissao) return
        val pendente = solicitacao ?: return
        solicitacao = null
        preferencias.edit().putBoolean("passos_permissao_solicitada", true).apply()
        ativarAposPermissao(pendente)
    }

    private fun ativarAposPermissao(resultado: MethodChannel.Result) {
        val atual = estado()
        if (atual == "pronto") assinar(resultado) else resultado.success(atual)
    }

    private fun assinar(resultado: MethodChannel.Result) {
        cliente.subscribe(contador)
            .addOnSuccessListener { resultado.success("pronto") }
            .addOnFailureListener { resultado.success("indisponivel") }
    }

    private fun consultar(inicio: Long?, fim: Long?, resultado: MethodChannel.Result) {
        if (inicio == null || fim == null || fim <= inicio || estado() != "pronto") {
            resultado.success(null)
            return
        }
        val minutos = ((fim - inicio + 59_999) / 60_000).toInt()
        val consulta = LocalDataReadRequest.Builder()
            .aggregate(contador)
            .bucketByTime(minutos, TimeUnit.MINUTES)
            .setTimeRange(inicio, fim, TimeUnit.MILLISECONDS)
            .build()
        cliente.readData(consulta)
            .addOnSuccessListener { leitura ->
                val total = leitura.buckets.sumOf { faixa ->
                    faixa.dataSets.sumOf { conjunto ->
                        conjunto.dataPoints.sumOf { it.getValue(LocalField.FIELD_STEPS).asInt() }
                    }
                }
                resultado.success(total)
            }
            .addOnFailureListener { resultado.success(null) }
    }
}
