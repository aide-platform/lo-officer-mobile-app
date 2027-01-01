package com.google.firebase.installations;

import com.google.firebase.FirebaseApp;
import com.google.firebase.annotations.concurrent.Background;
import com.google.firebase.annotations.concurrent.Blocking;
import com.google.firebase.components.Component;
import com.google.firebase.components.ComponentContainer;
import com.google.firebase.components.Lazy;
import com.google.firebase.components.Qualified;
import com.google.firebase.concurrent.FirebaseExecutors;
import com.google.firebase.heartbeatinfo.HeartBeatController;
import com.google.firebase.installations.local.IidStore;
import com.google.firebase.installations.remote.FirebaseInstallationServiceClient;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Executor;
import java.util.concurrent.ExecutorService;

/**
 * Starts Firebase Installations with an encrypted token store (CIRA audit 2.7).
 *
 * The Firebase SDK writes its auth and refresh token as plain JSON and has no setting to change that. The manifest removes
 * the SDK's own registrar and names this one. It builds the same object as the SDK does and swaps only the store.
 * It is in the SDK's package because the constructor is package-private: when an SDK update changes it, the build fails.
 */
public class EncryptedInstallationsRegistrar extends FirebaseInstallationsRegistrar {

    @Override
    @SuppressWarnings({"unchecked", "rawtypes"})
    public List<Component<?>> getComponents() {
        List<Component<?>> components = new ArrayList<>();
        boolean replaced = false;
        for (Component<?> component : super.getComponents()) {
            if (component.getProvidedInterfaces().contains(Qualified.unqualified(FirebaseInstallationsApi.class))) {
                components.add(((Component) component).withFactory(EncryptedInstallationsRegistrar::create));
                replaced = true;
            } else {
                components.add(component);
            }
        }
        if (!replaced) {
            throw new IllegalStateException("Firebase Installations component not found");
        }
        return components;
    }

    private static FirebaseInstallationsApi create(ComponentContainer container) {
        FirebaseApp app = container.get(FirebaseApp.class);
        ExecutorService background = container.get(Qualified.qualified(Background.class, ExecutorService.class));
        Executor network = FirebaseExecutors.newSequentialExecutor(container.get(Qualified.qualified(Blocking.class, Executor.class)));
        return new FirebaseInstallations(
                background,
                network,
                app,
                new FirebaseInstallationServiceClient(app.getApplicationContext(), container.getProvider(HeartBeatController.class)),
                new EncryptedPersistedInstallation(app),
                Utils.getInstance(),
                new Lazy<>(() -> new IidStore(app)),
                new RandomFidGenerator());
    }
}
