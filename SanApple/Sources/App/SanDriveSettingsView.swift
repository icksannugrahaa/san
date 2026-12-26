import SwiftUI

/// Embedded in the Integrations settings panel.
/// Non-secret settings live in `UserDefaults`; the bearer token is stored in Keychain.
struct SanDriveSettingsSection: View {
    @ObservedObject private var sanDrive = SanDriveStore.shared
    #if !APPSTORE
    @ObservedObject private var mount = SanDriveMountManager.shared
    @State private var webdavUser: String = SanDriveStore.shared.webdavUser
    @State private var mountPath: String = SanDriveStore.shared.mountPath
    @State private var autoMount: Bool = SanDriveStore.shared.autoMount
    #endif
    @State private var baseURL: String = SanDriveStore.shared.baseURLString
    @State private var token: String = SanDriveStore.shared.currentToken
    @State private var rootPrefix: String = SanDriveStore.shared.rootPrefix
    @State private var connecting: Bool = false
    @State private var statusText: String? = nil

    private var canConnect: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !connecting
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle().fill(Color(hex: "#60A5FA")).frame(width: 8, height: 8)
                Text(verbatim: "SanDrive").font(.system(size: 12, weight: .semibold))
                if sanDrive.isConfigured {
                    Text(verbatim: "Connected")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color(hex: "#34D399"))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(hex: "#34D399").opacity(0.15))
                        .clipShape(Capsule())
                }
                Spacer()
                if sanDrive.isConfigured {
                    Button("Disconnect") {
                        sanDrive.disconnect()
                        token = ""
                        statusText = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Button {
                    connecting = true
                    statusText = nil
                    Task {
                        let health = await sanDrive.connectAndVerify(
                            baseURL: baseURL,
                            token: token,
                            rootPrefix: rootPrefix
                        )
                        connecting = false
                        if let health {
                            let label = health.nodeId ?? health.service ?? "gateway"
                            statusText = "Connected (\(label))"
                        } else {
                            statusText = nil
                        }
                    }
                } label: {
                    if connecting {
                        ProgressView().scaleEffect(0.5).frame(width: 14, height: 14)
                    } else {
                        Text(sanDrive.isConfigured ? "Verify & Save" : "Connect")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!canConnect)
            }

            TextField("https://sandrive.sandroid.my.id", text: $baseURL)
                .textFieldStyle(.roundedBorder)
            SecureField("Bearer token", text: $token)
                .textFieldStyle(.roundedBorder)
            TextField("/san", text: $rootPrefix)
                .textFieldStyle(.roundedBorder)

            if let err = sanDrive.lastError {
                Text(err)
                    .font(.system(size: 10))
                    .foregroundColor(Color(hex: "#F87171"))
                    .fixedSize(horizontal: false, vertical: true)
            } else if let status = statusText {
                Text(status)
                    .font(.system(size: 10))
                    .foregroundColor(Color(hex: "#34D399"))
            }

            Text(verbatim: "Uploads from File Shelf go to \(SanDrivePath.join(rootPrefix, "shelf")) · token stored in Keychain")
                .font(.system(size: 10))
                .foregroundColor(Color(hex: "#8E939C"))
                .fixedSize(horizontal: false, vertical: true)

            #if !APPSTORE
            Divider().padding(.vertical, 3)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(verbatim: "Finder Mount (rclone NFS)")
                        .font(.system(size: 11, weight: .semibold))
                    if mount.state == .mounted {
                        Text(verbatim: "Mounted")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Color(hex: "#34D399"))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: "#34D399").opacity(0.15))
                            .clipShape(Capsule())
                    }
                    Spacer()
                    switch mount.state {
                    case .mounted:
                        Button("Open in Finder") {
                            mount.openInFinder()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        Button("Unmount") {
                            mount.unmount()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    case .mounting:
                        ProgressView().scaleEffect(0.5).frame(width: 14, height: 14)
                        Text(verbatim: "Mounting…")
                            .font(.system(size: 10))
                            .foregroundColor(Color(hex: "#8E939C"))
                    case .unmounting:
                        ProgressView().scaleEffect(0.5).frame(width: 14, height: 14)
                        Text(verbatim: "Unmounting…")
                            .font(.system(size: 10))
                            .foregroundColor(Color(hex: "#8E939C"))
                    case .unmounted:
                        Button("Mount in Finder") {
                            sanDrive.setWebDAVUser(webdavUser)
                            sanDrive.setMountPath(mountPath)
                            mount.mount()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(
                            !sanDrive.isConfigured
                                || webdavUser.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || mount.rclonePath == nil
                        )
                    }
                }

                TextField("WebDAV User (e.g. san-d00ac4)", text: $webdavUser)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: webdavUser) { _, newValue in
                        sanDrive.setWebDAVUser(newValue)
                    }
                    .disabled(mount.state == .mounted || mount.state == .mounting)

                TextField("~/SanDrive", text: $mountPath)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: mountPath) { _, newValue in
                        sanDrive.setMountPath(newValue)
                    }
                    .disabled(mount.state == .mounted || mount.state == .mounting)

                Toggle("Auto-mount in Finder when SAN starts", isOn: $autoMount)
                    .controlSize(.small)
                    .font(.system(size: 11))
                    .onChange(of: autoMount) { _, newValue in
                        sanDrive.setAutoMount(newValue)
                    }

                if let mountErr = mount.lastError {
                    Text(mountErr)
                        .font(.system(size: 10))
                        .foregroundColor(Color(hex: "#F87171"))
                        .fixedSize(horizontal: false, vertical: true)
                } else if mount.rclonePath == nil {
                    Text(verbatim: "Install rclone: brew install rclone")
                        .font(.system(size: 10))
                        .foregroundColor(Color(hex: "#FBBF24"))
                }
            }
            #endif
        }
    }
}
