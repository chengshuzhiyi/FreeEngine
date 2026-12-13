// SPDX-License-Identifier: GPL-3.0-or-later
// Deployment scan entry point and standalone scene for the FreeKill client.
import QtQuick
import QtQuick.Particles as Sparks
import QtQuick.Timeline
import QtQuick.VectorImage
import QtQuick3D
import QtQuick3D.AssetUtils
import QtQuick3D.Effects
import QtQuick3D.Helpers
import QtQuick3D.Particles3D
import QtQuick3D.Physics

Window {
    id: window
    width: 800
    height: 540
    visible: true
    color: "#0b1525"
    title: "新月引擎 · Qt Quick 3D"
    readonly property bool preview: Qt.application.arguments.indexOf("--preview") >= 0
    // Windows skips GPU rendering for fully hidden or off-screen windows.
    flags: preview ? Qt.Window : Qt.Tool | Qt.FramelessWindowHint
                                 | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    opacity: preview ? 1 : 0.005

    PhysicsWorld {
        scene: world
        gravity: Qt.vector3d(0, -980, 0)
        running: true
    }

    View3D {
        id: view
        anchors.fill: parent
        camera: camera
        environment: SceneEnvironment {
            backgroundMode: SceneEnvironment.Color
            clearColor: "#102136"
            antialiasingMode: SceneEnvironment.MSAA
            antialiasingQuality: SceneEnvironment.High
            effects: ColorMaster { greenStrength: 1; saturation: 0.08 }
        }
        Node {
            id: pivot
            y: -27
            eulerRotation.x: -16
            PerspectiveCamera { id: camera; z: 560; fieldOfView: 36 }
        }
        DirectionalLight {
            eulerRotation: Qt.vector3d(-42, -35, 0)
            brightness: 1.7
            ambientColor: "#434e62"
            castsShadow: true
        }
        DirectionalLight {
            eulerRotation: Qt.vector3d(35, 125, 0)
            color: "#95e9ff"
            brightness: 2.2
        }
        Node {
            id: world
            RuntimeLoader {
                id: crystal
                source: "crystal.gltf"
                onStatusChanged: {
                    if (status === RuntimeLoader.Error)
                        console.error(errorString)
                }
            }
            Model {
                source: "#Cylinder"
                y: -105
                scale: Qt.vector3d(2.5, 0.18, 2.5)
                materials: PrincipledMaterial { baseColor: "#112032"; roughness: 0.55 }
            }
            Model {
                source: "#Cylinder"
                y: -96
                scale: Qt.vector3d(2.42, 0.035, 2.42)
                materials: PrincipledMaterial { baseColor: "#edbd76"; metalness: 0.2 }
            }
            StaticRigidBody {
                y: -92
                collisionShapes: BoxShape { extents: Qt.vector3d(200, 4, 200) }
                Model {
                    source: "#Cylinder"
                    scale: Qt.vector3d(2.34, 0.04, 2.34)
                    materials: PrincipledMaterial { baseColor: "#365371" }
                }
            }
            DynamicRigidBody {
                id: bead
                position: Qt.vector3d(80, 60, 17)
                collisionShapes: SphereShape { diameter: 20 }
                Model {
                    source: "#Sphere"
                    scale: Qt.vector3d(0.2, 0.2, 0.2)
                    materials: PrincipledMaterial { baseColor: "#ffca6a"; roughness: 0.22 }
                }
            }
            ParticleSystem3D {
                y: -88
                startTime: 2000
                ModelParticle3D {
                    id: glints
                    maxAmount: 90
                    delegate: Model {
                        source: "#Cube"
                        materials: DefaultMaterial { lighting: DefaultMaterial.NoLighting; diffuseColor: "#b5edfc" }
                    }
                }
                ParticleEmitter3D {
                    particle: glints
                    emitRate: 24
                    lifeSpan: 3200
                    particleScale: 0.014
                    particleEndScale: 0
                    velocity: VectorDirection3D {
                        direction: Qt.vector3d(0, 60, 0)
                        directionVariation: Qt.vector3d(42, 18, 42)
                    }
                }
            }
        }
        OrbitCameraController { origin: pivot; camera: camera; panEnabled: false }
    }

    Timeline {
        enabled: true
        startFrame: 0
        endFrame: 360
        animations: TimelineAnimation { from: 0; to: 360; duration: 12000; running: true; loops: Animation.Infinite }
        KeyframeGroup {
            target: crystal
            property: "eulerRotation.y"
            Keyframe { frame: 0; value: 0 }
            Keyframe { frame: 360; value: 360 }
        }
    }

    // A small lossless WebP sprite, decoded by Qt's imageformats plugin.
    Image {
        id: sprite
        source: "glow.webp"
        visible: false
    }
    Sparks.ParticleSystem {
        anchors.fill: parent
        Sparks.ImageParticle { source: sprite.source; alpha: 0.6 }
        Sparks.Emitter {
            width: parent.width
            y: parent.height
            emitRate: 18
            lifeSpan: 5400
            size: 3
            endSize: 0
            velocity: Sparks.PointDirection { y: -100; yVariation: 25; xVariation: 24 }
        }
    }
    VectorImage { id: logo; source: "moon.svg"; x: 30; y: 28 }
    Text {
        x: 76; y: 26
        color: "#eef5ff"
        font.pixelSize: 23
        text: "新月引擎"
    }
    Text {
        x: 32; y: 72
        color: "#adcbdf"
        font.pixelSize: 14
        text: "Qt Quick 3D   /   glTF 2.0"
    }
    Text {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: 18
        color: "#c3dbec"
        font.pixelSize: 15
        text: "拖动旋转视角　·　滚轮缩放"
    }

    Timer {
        interval: 200
        running: !window.preview
        repeat: true
        onTriggered: {
            if (crystal.status !== RuntimeLoader.Success || sprite.status !== Image.Ready
                    || logo.implicitWidth <= 0 || Math.abs(bead.y + 80) > 2 || Math.abs(crystal.eulerRotation.y) < 8
                    || view.width === 0 || view.height === 0)
                return
            stop()
            window.contentItem.grabToImage(function(result) {
                if (result.saveToFile("scene.png"))
                    console.log("FK_QT_ADDONS_OK", "bead", bead.y, "angle", crystal.eulerRotation.y)
                Qt.quit()
            })
        }
    }
    Timer {
        interval: 12000
        running: !window.preview
        onTriggered: {
            console.error("Qt add-ons timeout", crystal.status, crystal.errorString,
                          sprite.status, logo.implicitWidth, bead.y, crystal.eulerRotation.y)
            Qt.quit()
        }
    }
}
