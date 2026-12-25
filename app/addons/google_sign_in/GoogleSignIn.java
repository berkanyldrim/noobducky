package com.berkanyldrim.noobducky;

import android.app.Activity;
import android.os.CancellationSignal;
import androidx.credentials.Credential;
import androidx.credentials.CredentialManager;
import androidx.credentials.CredentialManagerCallback;
import androidx.credentials.GetCredentialRequest;
import androidx.credentials.GetCredentialResponse;
import androidx.credentials.exceptions.GetCredentialCancellationException;
import androidx.credentials.exceptions.GetCredentialException;
import androidx.credentials.exceptions.NoCredentialException;
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption;
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential;

/** Google's own sign-in window. online.gd starts it and asks for the answer every frame. */
public final class GoogleSignIn {
	/** Empty while waiting, then "ok:" and the identity token, "cancelled", "no_google" or "google_failed". */
	private static volatile String answer = "";

	public static String answer() {
		return answer;
	}

	public static void start(Activity activity, String clientId, String nonce) {
		answer = "";
		activity.runOnUiThread(() -> {
			try {
				GetCredentialRequest request = new GetCredentialRequest.Builder()
						.addCredentialOption(new GetSignInWithGoogleOption.Builder(clientId).setNonce(nonce).build())
						.build();
				CredentialManager.create(activity).getCredentialAsync(activity, request, new CancellationSignal(), Runnable::run,
						new CredentialManagerCallback<GetCredentialResponse, GetCredentialException>() {
							@Override
							public void onResult(GetCredentialResponse response) {
								Credential got = response.getCredential();
								try {
									answer = "ok:" + GoogleIdTokenCredential.createFrom(got.getData()).getIdToken();
								} catch (RuntimeException e) {
									answer = "google_failed";
								}
							}

							@Override
							public void onError(GetCredentialException e) {
								answer = e instanceof GetCredentialCancellationException ? "cancelled"
										: e instanceof NoCredentialException ? "no_google" : "google_failed";
							}
						});
			} catch (RuntimeException e) {
				answer = "google_failed";
			}
		});
	}
}
