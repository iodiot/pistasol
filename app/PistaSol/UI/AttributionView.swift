import PistaSolKit
import SwiftUI

struct AttributionView: View {
    let manifest: PackManifest

    var body: some View {
        List {
            Section("City data") {
                ForEach(manifest.sources, id: \.self) { source in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(source.name).font(StyleE.serif(15, bold: true))
                        Text("\(source.licence) · \(source.date)").font(StyleE.serif(12)).foregroundStyle(Color(StyleE.secondaryText))
                    }
                }
            }
            Section("Map") {
                Text("Map rendering by MapLibre Native (BSD 2-Clause).").font(StyleE.serif(14))
                Text("Map data © OpenStreetMap contributors, available under the Open Database License.").font(StyleE.serif(14))
            }
            Section("Estimates") {
                Text("Building heights come from OpenStreetMap and, in Spain, the Cadastre; where unknown, a usual height is assumed. Tree sizes are estimated from the city's tree inventory. Shadows are estimates.")
                    .font(StyleE.serif(13))
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(StyleE.sheet))
        .foregroundStyle(Color(StyleE.sheetText))
        .navigationTitle("Data sources")
    }
}
