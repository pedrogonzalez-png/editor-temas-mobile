package com.end4local.editor_temas_mobile

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class UpdateFileProvider : FileProvider()

class MainActivity : FlutterActivity() {
    private val alias = "editor-temas-github-token-v1"
    private val tokenFile get() = AtomicFile(File(noBackupFilesDir, "github-token.enc"))
    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        return generator.generateKey()
    }
    private fun saveToken(value: String) {
        require(value.isNotBlank() && value.length < 4096)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val bytes = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        val out = tokenFile.startWrite()
        try {
            out.write(cipher.iv.size)
            out.write(cipher.iv)
            out.write(bytes)
            tokenFile.finishWrite(out)
        } catch (e: Exception) { tokenFile.failWrite(out); throw e }
    }
    private fun readToken(): String? {
        if (!tokenFile.baseFile.exists()) return null
        val data = tokenFile.readFully()
        require(data.isNotEmpty())
        val length = data[0].toInt() and 255
        require(length in 12..16 && data.size > 1+length+16)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128,data.copyOfRange(1,1+length)))
        return String(cipher.doFinal(data.copyOfRange(1+length,data.size)),Charsets.UTF_8)
    }
    @Suppress("DEPRECATION")
    private fun version(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo): Set<String> =
        (if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners else info.signatures)
            ?.map { it.toCharsString() }?.toSet() ?: emptySet()
    @Suppress("DEPRECATION")
    private fun install(path: String): String {
        val apk = File(path).canonicalFile
        val root = File(cacheDir,"updates").canonicalFile
        require(apk.parentFile == root && apk.isFile && apk.name.endsWith(".apk"))
        val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        val current = packageManager.getPackageInfo(packageName,flags)
        val next = packageManager.getPackageArchiveInfo(apk.path,flags)
            ?: throw IllegalArgumentException("APK inválido.")
        if(next.packageName != packageName || version(next) <= version(current) ||
            signers(current).isEmpty() || signers(next) != signers(current))
            throw IllegalArgumentException("APK incompatível com a assinatura ou versão instalada. Não desinstale o aplicativo.")
        if(Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()){
            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,Uri.parse("package:" + packageName)))
            return "permission"
        }
        val uri=FileProvider.getUriForFile(this,packageName+".updates",apk)
        startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri,"application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
        return "installer"
    }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"com.end4local.editor_temas_mobile/update")
            .setMethodCallHandler { call,result ->
                try {
                    when(call.method) {
                        "installedBuild" -> result.success(version(packageManager.getPackageInfo(packageName,0)))
                        "saveToken" -> { saveToken(call.arguments as String); result.success(null) }
                        "readToken" -> result.success(readToken())
                        "deleteToken" -> { tokenFile.delete(); result.success(null) }
                        "installApk" -> result.success(install(call.arguments as String))
                        else -> result.notImplemented()
                    }
                } catch(e: Exception) {
                    val message=if(call.method=="installApk" && e is IllegalArgumentException)
                        e.message ?: "APK inválido." else "Não foi possível concluir a operação no Android."
                    result.error("UPDATE",message,null)
                }
            }
    }
}
