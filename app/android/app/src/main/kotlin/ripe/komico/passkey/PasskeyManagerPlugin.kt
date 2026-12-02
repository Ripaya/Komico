package ripe.komico.passkey

import android.app.Activity
import androidx.credentials.CreatePublicKeyCredentialRequest
import androidx.credentials.CreatePublicKeyCredentialResponse
import androidx.credentials.CredentialManager
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetPublicKeyCredentialOption
import androidx.credentials.PublicKeyCredential
import androidx.credentials.exceptions.CreateCredentialCancellationException
import androidx.credentials.exceptions.CreateCredentialException
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Android Credential Manager Passkey bridge (`ripe.komico/passkey`).
 * Creates and authenticates WebAuthn / FIDO2 passkeys bound to the user's Komico handle.
 */
class PasskeyManagerPlugin(
    private val activity: Activity,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "ripe.komico/passkey"
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val credentialManager: CredentialManager by lazy { CredentialManager.create(activity) }
    private var channel: MethodChannel? = null

    fun register(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, CHANNEL_NAME).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "createPasskey" -> {
                val requestJson = call.argument<String>("requestJson")
                if (requestJson.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "requestJson is required", null)
                    return
                }
                scope.launch {
                    try {
                        val createRequest = CreatePublicKeyCredentialRequest(requestJson = requestJson)
                        val response = credentialManager.createCredential(
                            context = activity,
                            request = createRequest,
                        )
                        if (response is CreatePublicKeyCredentialResponse) {
                            result.success(response.registrationResponseJson)
                        } else {
                            result.error("UNEXPECTED_RESPONSE", "Credential response was not a public key credential", null)
                        }
                    } catch (cancelled: CreateCredentialCancellationException) {
                        result.error("CANCELLED", cancelled.message ?: "User cancelled passkey creation", null)
                    } catch (e: CreateCredentialException) {
                        result.error("CREATE_PASSKEY_FAILED", e.errorMessage?.toString() ?: e.message, e.type)
                    } catch (e: Throwable) {
                        result.error("PASSKEY_ERROR", e.message ?: "Unexpected passkey error", null)
                    }
                }
            }

            "authenticatePasskey" -> {
                val requestJson = call.argument<String>("requestJson")
                if (requestJson.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "requestJson is required", null)
                    return
                }
                scope.launch {
                    try {
                        val option = GetPublicKeyCredentialOption(requestJson = requestJson)
                        val getRequest = GetCredentialRequest(listOf(option))
                        val response = credentialManager.getCredential(
                            context = activity,
                            request = getRequest,
                        )
                        val credential = response.credential
                        if (credential is PublicKeyCredential) {
                            result.success(credential.authenticationResponseJson)
                        } else {
                            result.error("UNEXPECTED_CREDENTIAL", "Returned credential was not a passkey", null)
                        }
                    } catch (cancelled: GetCredentialCancellationException) {
                        result.error("CANCELLED", cancelled.message ?: "User cancelled passkey authentication", null)
                    } catch (e: GetCredentialException) {
                        result.error("AUTH_PASSKEY_FAILED", e.errorMessage?.toString() ?: e.message, e.type)
                    } catch (e: Throwable) {
                        result.error("PASSKEY_ERROR", e.message ?: "Unexpected passkey error", null)
                    }
                }
            }

            else -> result.notImplemented()
        }
    }

    fun dispose() {
        channel?.setMethodCallHandler(null)
        scope.cancel()
    }
}
