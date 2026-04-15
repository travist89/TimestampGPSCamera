import SwiftUI
import AVFoundation
import CoreLocation
import MapKit

@main
struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var image: UIImage?
    @State private var showCamera = false
    @StateObject var locationManager = LocationManager()
    
    var body: some View {
        VStack(spacing: 20) {
            // IMAGE PREVIEW AREA
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 350)
                    .cornerRadius(12)
                Text("Saved to Photos!")
                    .font(.caption)
                    .foregroundColor(.green)
                    .bold()
            } else {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.secondary.opacity(0.2))
                    .frame(height: 350)
                    .overlay(Text("No Photo Taken").foregroundColor(.gray))
            }
            
            // ADDRESS DROPDOWN AND REFRESH BUTTON
            VStack(alignment: .leading) {
                Text("Select Worksite Address:")
                    .font(.caption)
                    .bold()
                
                HStack {
                    Picker("Address", selection: $locationManager.selectedAddress) {
                        ForEach(locationManager.nearbyAddresses, id: \.self) { addr in
                            Text(addr).tag(addr)
                        }
                    }
                    .pickerStyle(.menu)
                    .padding(10)
                    .background(Color.secondary.opacity(0.1))
                    .cornerRadius(8)
                    
                    Spacer()
                    
                    // THE REFRESH BUTTON
                    Button(action: {
                        locationManager.refreshLocation()
                    }) {
                        Image(systemName: "arrow.clockwise.circle.fill")
                            .font(.title)
                            .foregroundColor(.blue)
                    }
                    .padding(.trailing, 10)
                }
            }
            .padding(.horizontal)
            
            Spacer()
            
            // CAMERA BUTTON
            Button(action: { showCamera = true }) {
                Label("Snap Photo with Info", systemImage: "camera.fill")
                    .font(.headline)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(12)
            }
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
        // OPENS THE CAMERA
        .sheet(isPresented: $showCamera) {
            // Format the raw GPS numbers to 5 decimal places
            let lat = String(format: "%.5f", locationManager.lastLocation?.latitude ?? 0)
            let lon = String(format: "%.5f", locationManager.lastLocation?.longitude ?? 0)
            
            CameraView(
                image: $image,
                infoLabel: "\(locationManager.selectedAddress)\nLat: \(lat), Lon: \(lon)"
            )
        }
    }
}

// --- CAMERA AND OVERLAY LOGIC ---
struct CameraView: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    var infoLabel: String
    
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    
    class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraView
        init(_ parent: CameraView) { self.parent = parent }
        
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            if let uiImage = info[.originalImage] as? UIImage {
                
                // 1. Add the text overlay
                let finalImage = addOverlay(to: uiImage, text: parent.infoLabel)
                
                // 2. Show it in the app preview
                parent.image = finalImage
                
                // 3. SAVE TO THE IPAD GALLERY
                UIImageWriteToSavedPhotosAlbum(finalImage, nil, nil, nil)
            }
            picker.dismiss(animated: true)
        }
        
        func addOverlay(to image: UIImage, text: String) -> UIImage {
            let timestamp = Date().formatted(date: .abbreviated, time: .shortened)
            let fullText = "\(timestamp)\n\(text)"
            
            let renderer = UIGraphicsImageRenderer(size: image.size)
            return renderer.image { context in
                // Draw the original photo
                image.draw(at: .zero)
                
                // Set up the text style
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: image.size.height * 0.03),
                    .foregroundColor: UIColor.yellow,
                    .backgroundColor: UIColor.black.withAlphaComponent(0.5)
                ]
                
                // Position the text at the bottom
                let rect = CGRect(
                    x: 40,
                    y: image.size.height - (image.size.height * 0.15),
                    width: image.size.width - 80,
                    height: image.size.height * 0.12
                )
                
                // Draw the text onto the image
                fullText.draw(in: rect, withAttributes: attrs)
            }
        }
    }
}

// --- GPS AND LOCATION LOGIC ---
class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    
    @Published var lastLocation: CLLocationCoordinate2D?
    @Published var nearbyAddresses: [String] = ["Searching..."]
    @Published var selectedAddress: String = "Searching..."
    
    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }
    
    // Triggered by the new Refresh button
    func refreshLocation() {
        DispatchQueue.main.async {
            self.nearbyAddresses = ["Searching..."]
            self.selectedAddress = "Searching..."
        }
        manager.startUpdatingLocation() // Wakes the GPS back up
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        
        // Stop updating so the dropdown doesn't refresh constantly
        manager.stopUpdatingLocation()
        
        DispatchQueue.main.async {
            self.lastLocation = location.coordinate
        }
        
        findNearbyAddresses(center: location.coordinate)
    }
    
    // Finds up to 10 adjacent addresses
    func findNearbyAddresses(center: CLLocationCoordinate2D) {
        // Expanded grid to look North, South, East, and West
        let offset = 0.0005 
        let coordsToSearch = [
            center, 
            CLLocationCoordinate2D(latitude: center.latitude + offset, longitude: center.longitude),
            CLLocationCoordinate2D(latitude: center.latitude - offset, longitude: center.longitude),
            CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude + offset),
            CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude - offset)
        ]
        
        Task {
            var foundAddresses: [String] = []
            
            for coord in coordsToSearch {
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = "\(coord.latitude), \(coord.longitude)"
                let search = MKLocalSearch(request: request)
                
                if let response = try? await search.start() {
                    // Loop through ALL results Apple returns for this spot
                    for item in response.mapItems {
                        let placemark = item.placemark
                        let sub = placemark.subThoroughfare ?? ""
                        let thoroughfare = placemark.thoroughfare ?? ""
                        let locality = placemark.locality ?? ""
                        let name = placemark.name ?? ""
                        
                        var street = "\(sub) \(thoroughfare)".trimmingCharacters(in: .whitespaces)
                        if street.isEmpty { street = name }
                        
                        let addr = "\(street), \(locality)".trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanAddr = addr.trimmingCharacters(in: CharacterSet(charactersIn: ", "))
                        
                        // Add it if it's new
                        if !cleanAddr.isEmpty && cleanAddr != "Unknown Address" && !foundAddresses.contains(cleanAddr) {
                            foundAddresses.append(cleanAddr)
                        }
                        
                        // Stop if we hit 10 addresses
                        if foundAddresses.count >= 10 { break }
                    }
                }
                if foundAddresses.count >= 10 { break }
            }
            
            // Update the UI
            DispatchQueue.main.async {
                if foundAddresses.isEmpty {
                    self.nearbyAddresses = ["Use Current GPS Only"]
                } else {
                    self.nearbyAddresses = foundAddresses
                    self.nearbyAddresses.append("Use Current GPS Only")
                }
                
                self.selectedAddress = self.nearbyAddresses.first ?? "Use Current GPS Only"
            }
        }
    }
}
