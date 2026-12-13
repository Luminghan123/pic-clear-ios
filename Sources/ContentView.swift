import SwiftUI
import PhotosUI
import UIKit

struct ContentView: View {
    @State private var showPicker = false
    @State private var inputImage: UIImage?
    @State private var outputImage: UIImage?
    @State private var isProcessing = false
    @State private var progress: Double = 0
    @State private var message = "选择一张图片开始"
    @State private var showPreview = false
    @State private var modelReady = false
    private let engine = SuperResolution()

    var body: some View {
        NavigationView {
            VStack(spacing: 18) {
                Spacer()
                if let img = outputImage {
                    Image(uiImage: img)
                        .resizable().scaledToFit()
                        .frame(maxHeight: 300)
                        .cornerRadius(14)
                        .shadow(radius: 6)
                } else if let img = inputImage {
                    Image(uiImage: img)
                        .resizable().scaledToFit()
                        .frame(maxHeight: 300)
                        .cornerRadius(14)
                        .shadow(radius: 6)
                } else {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 72))
                        .foregroundColor(.accentColor)
                }

                Text(message)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)

                if isProcessing {
                    ProgressView(value: progress, total: 1.0)
                        .progressViewStyle(LinearProgressViewStyle(tint: .accentColor))
                    Text("\(Int(progress * 100))%")
                        .font(.caption).foregroundColor(.secondary)
                }

                HStack(spacing: 14) {
                    Button {
                        showPicker = true
                    } label: {
                        Label("选图", systemImage: "photo")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isProcessing)

                    Button {
                        start()
                    } label: {
                        Label("变清晰", systemImage: "wand.and.stars")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isProcessing || inputImage == nil || !modelReady)
                }
                .padding(.horizontal)

                HStack(spacing: 14) {
                    Button {
                        showPreview = true
                    } label: {
                        Label("对比", systemImage: "square.on.square")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(outputImage == nil)

                    Button {
                        save()
                    } label: {
                        Label("保存到相册", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(outputImage == nil)
                }
                .padding(.horizontal)

                Spacer()
            }
            .padding()
            .navigationTitle("图片变清晰")
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear(perform: loadModel)
        .sheet(isPresented: $showPicker) {
            ImagePicker { img in
                inputImage = img
                outputImage = nil
                message = "已选图，点「变清晰」开始处理"
            }
        }
        .sheet(isPresented: $showPreview) {
            CompareView(before: inputImage, after: outputImage)
        }
    }

    private func loadModel() {
        do {
            try engine.load()
            modelReady = true
            message = "就绪 · 选一张图片开始"
        } catch {
            message = "模型加载失败：\(error.localizedDescription)"
        }
    }

    private func start() {
        guard let img = inputImage else { return }
        isProcessing = true
        progress = 0
        message = "处理中…（大图可能需要一两分钟）"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let out = try self.engine.process(image: img) { p in
                    DispatchQueue.main.async { self.progress = p }
                }
                DispatchQueue.main.async {
                    self.outputImage = out
                    self.isProcessing = false
                    self.progress = 1
                    self.message = "完成！可对比或保存"
                }
            } catch {
                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.message = "失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func save() {
        guard let out = outputImage else { return }
        UIImageWriteToSavedPhotosAlbum(out, nil, nil, nil)
        message = "已保存到相册"
    }
}

struct ImagePicker: UIViewControllerRepresentable {
    let onPick: (UIImage) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var cfg = PHPickerConfiguration()
        cfg.filter = .images
        cfg.selectionLimit = 1
        let vc = PHPickerViewController(configuration: cfg)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: ImagePicker
        init(_ p: ImagePicker) { parent = p }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let item = results.first?.itemProvider,
                  item.canLoadObject(ofClass: UIImage.self) else { return }
            item.loadObject(ofClass: UIImage.self) { obj, _ in
                if let img = obj as? UIImage {
                    DispatchQueue.main.async { parent.onPick(img) }
                }
            }
        }
    }
}

struct CompareView: View {
    let before: UIImage?
    let after: UIImage?
    @State private var split: CGFloat = 0.5
    @Environment(\.presentationMode) var mode

    var body: some View {
        VStack {
            if let b = before, let a = after {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Image(uiImage: b).resizable().scaledToFit().frame(width: g.size.width)
                        Image(uiImage: a).resizable().scaledToFit().frame(width: g.size.width)
                            .mask(
                                Rectangle()
                                    .frame(width: g.size.width * split)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            )
                    }
                }
                Slider(value: $split, in: 0...1).padding()
                Text("左：原图　右：高清图（拖动滑块对比）")
                    .font(.caption).foregroundColor(.secondary)
            }
            Button("关闭") { mode.wrappedValue.dismiss() }
                .buttonStyle(.borderedProminent)
                .padding()
        }
    }
}
