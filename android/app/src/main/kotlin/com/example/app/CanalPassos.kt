package br.com.bigchefgarcom

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.fitness.FitnessLocal
import com.google.android.gms.fitness.LocalRecordingClient
import com.google.android.gms.fitness.data.LocalDataType
import com.google.android.gms.fitness.data.LocalField
import com.google.android.gms.fitness.request.LocalDataReadRequest
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit

internal class CanalPassos(private val activity: MainActivity) : EventChannel.StreamHandler {
    private val contador = LocalDataType.TYPE_STEP_COUNT_DELTA
    private val cliente by lazy { FitnessLocal.getLocalRecordingClient(activity) }
    private val preferencias by lazy { activity.getPreferences(0) }
    private var solicitacao: MethodChannel.Result? = null
    private val codigoPermissao = 21041
    private val permissao = Manifest.permission.ACTIVITY_RECOGNITION
    private val sensores by lazy { activity.getSystemService(SensorManager::class.java) }
    private var observador: SensorEventListener? = null

    fun registrar(messenger: BinaryMessenger) {
        EventChannel(messenger, "bigchef/passos/ao_vivo").setStreamHandler(this)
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

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        pararLeitura()
        val base = ((arguments as? Map<*, *>)?.get("total") as? Number)?.toInt()
        val manager = sensores
        if (base == null || manager == null || estado() != "pronto") {
            events.endOfStream()
            return
        }
        // A base do atendimento vem do histórico local. Nunca lançar o total
        // do contador desde a inicialização do aparelho como passos do turno.
        val inicio = SystemClock.elapsedRealtimeNanos()
        val listener = object : SensorEventListener {
            var referencia: Int? = null
            var ultimo = inicio
            var passos = 0

            override fun onSensorChanged(event: SensorEvent) {
                if (observador !== this || event.values.isEmpty()) return
                if (event.sensor.type == Sensor.TYPE_STEP_COUNTER) {
                    val atual = event.values[0].toInt()
                    val anterior = referencia
                    if (anterior != null && event.timestamp <= ultimo) return
                    referencia = atual
                    if (anterior == null || atual <= anterior) return
                    passos += atual - anterior
                } else {
                    if (event.timestamp <= ultimo || event.values[0] <= 0f) return
                    passos++
                }
                ultimo = event.timestamp
                events.success(base + passos)
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
        }
        // Apenas uma fonte ao vivo. O histórico do Google continua disponível
        // se o fabricante não oferecer leitura direta ou a permissão mudar.
        for (tipo in listOf(Sensor.TYPE_STEP_DETECTOR, Sensor.TYPE_STEP_COUNTER)) {
            val sensor = manager.getDefaultSensor(tipo) ?: continue
            val registrado = try {
                manager.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_NORMAL)
            } catch (_: SecurityException) {
                false
            }
            if (registrado) {
                observador = listener
                return
            }
        }
        events.endOfStream()
    }

    override fun onCancel(arguments: Any?) = pararLeitura()

    fun pararLeitura() {
        val anterior = observador ?: return
        observador = null
        sensores?.unregisterListener(anterior)
    }

    private fun estado(): String {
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
