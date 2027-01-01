import SceneKit
import SwiftUI

/// Rotatable wireframe surface of a map (row = y, column = x, height = value).
struct MapSurfaceView: NSViewRepresentable {
    let cells: [[Double]]

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.backgroundColor = .clear
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        let scene = SCNScene()
        let flat = cells.flatMap { $0 }.filter { $0.isFinite }
        if let lo = flat.min(), let hi = flat.max(), cells.count > 1, (cells.first?.count ?? 0) > 1 {
            let (rows, cols) = (cells.count, cells[0].count)
            let span = max(hi - lo, 1e-9)
            var vertices: [SCNVector3] = []
            for r in 0..<rows { for c in 0..<cols {
                let v = cells[r][c].isFinite ? (cells[r][c] - lo) / span : 0
                vertices.append(SCNVector3(Double(c) / Double(cols - 1) * 4 - 2, v * 2 - 1, Double(r) / Double(rows - 1) * 4 - 2))
            } }
            var indices: [Int32] = []
            for r in 0..<rows - 1 { for c in 0..<cols - 1 {
                let a = Int32(r * cols + c), b = a + 1, d = a + Int32(cols), e = d + 1
                indices += [a, b, d, b, e, d]
            } }
            let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices)],
                                       elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
            let material = SCNMaterial()
            material.diffuse.contents = NSColor.systemTeal
            material.isDoubleSided = true
            material.fillMode = .lines
            geometry.materials = [material]
            scene.rootNode.addChildNode(SCNNode(geometry: geometry))
            let camera = SCNNode()
            camera.camera = SCNCamera()
            camera.position = SCNVector3(4, 3, 6)
            camera.look(at: SCNVector3Zero)
            scene.rootNode.addChildNode(camera)
        }
        view.scene = scene
    }
}
