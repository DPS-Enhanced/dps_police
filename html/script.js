const CameraApp = new Vue({
    el: "#camcontainer",
    data: {
        camerasOpen: false,
        cameraLabel: ":)",
        connectLabel: "CONNECTED",
        ipLabel: "192.168.0.1",
        dateLabel: "04/09/1999",
        timeLabel: "16:27:49",
    },
    methods: {
        OpenCameras(label, connected, cameraId, time) {
            var today = new Date();
            var date = today.getDate() + '/' + (today.getMonth() + 1) + '/' + today.getFullYear();
            var formatTime = "00:" + time;

            this.camerasOpen = true;
            this.ipLabel = "145.101.0." + cameraId;
            if (connected) {
                $("#blockscreen").css("display", "none");
                this.cameraLabel = label;
                this.connectLabel = "CONNECTED";
                this.dateLabel = date;
                this.timeLabel = formatTime;

                $("#connectedlabel").removeClass("disconnect");
                $("#connectedlabel").addClass("connect");
            } else {
                $("#blockscreen").css("display", "block");
                this.cameraLabel = "ERROR #400: BAD REQUEST";
                this.connectLabel = "CONNECTION FAILED";
                this.dateLabel = "ERROR";
                this.timeLabel = "ERROR";

                $("#connectedlabel").removeClass("connect");
                $("#connectedlabel").addClass("disconnect");
            }
        },

        CloseCameras() {
            this.camerasOpen = false;
            $("#blockscreen").css("display", "none");
        },

        UpdateCameraLabel(label) {
            this.cameraLabel = label;
        },

        UpdateCameraTime(time) {
            var formatTime = "00:" + time;
            this.timeLabel = formatTime;
        },
    }
});

HeliCam = {};
Fingerprint = {};

HeliCam.Open = () => {
    $("#helicontainer").css("display", "block");
    $(".scanBar").css("height", "0%");
}

HeliCam.UpdateScan = (data) => {
    $(".scanBar").css("height", data.scanvalue + "%");
}

HeliCam.UpdateVehicleInfo = (data) => {
    $(".vehicleinfo").css("display", "block");
    $(".scanBar").css("height", "100%");
    // DPS: written as plain text, never as HTML. A number plate is text a player can influence,
    // and as HTML a crafted plate could run code in the screen of the officer looking at it.
    $(".heli-model").find("p").text("MODEL: " + String(data.model ?? ""));
    $(".heli-plate").find("p").text("PLATE: " + String(data.plate ?? ""));
    $(".heli-street").find("p").text(String(data.street ?? ""));
    $(".heli-speed").find("p").text((Number(data.speed) || 0) + " KM/U");
}

HeliCam.DisableVehicleInfo = () => {
    $(".vehicleinfo").css("display", "none");
}

HeliCam.Close = () => {
    $("#helicontainer").css("display", "none");
    $(".vehicleinfo").css("display", "none");
    $(".scanBar").css("height", "0%");
}

// DPS: true only while the fingerprint scanner is on screen, so a scan cannot be sent without one.
let fingerprintOpen = false;

Fingerprint.Open = () => {
    fingerprintOpen = true;
    $(".fingerprint-container").fadeIn(150);
    $(".fingerprint-id").html("Fingerprint ID<p>No result</p>");
}

Fingerprint.Close = () => {
    // Always tell the game, even if the scanner is not showing: that call is what gives the
    // player their mouse and keyboard back.
    fingerprintOpen = false;
    $(".fingerprint-container").fadeOut(150);
    $.post(`https://${GetParentResourceName()}/closeFingerprint`);
}

Fingerprint.Update = (data) => {
    // DPS: plain text, never HTML.
    $(".fingerprint-id > p").text(String(data.fingerprintId ?? "No result"));
}

$(document).on('click', '.take-fingerprint', () => {
    if (!fingerprintOpen) return;
    $.post(`https://${GetParentResourceName()}/doFingerScan`);
})

document.onreadystatechange = () => {
    if (document.readyState === "complete") {
        window.addEventListener('message', (event) => {
            // DPS: ignore anything that is not one of our own messages.
            if (!event.data || typeof event.data !== "object" || typeof event.data.type !== "string") return;

            if (event.data.type == "enablecam") {
                CameraApp.OpenCameras(event.data.label, event.data.connected, event.data.id, event.data.time);
            } else if (event.data.type == "disablecam") {
                CameraApp.CloseCameras();
            } else if (event.data.type == "updatecam") {
                CameraApp.UpdateCameraLabel(event.data.label);
            } else if (event.data.type == "updatecamtime") {
                CameraApp.UpdateCameraTime(event.data.time);
            } else if (event.data.type == "heliopen") {
                HeliCam.Open();
            } else if (event.data.type == "heliclose") {
                HeliCam.Close();
            } else if (event.data.type == "heliscan") {
                HeliCam.UpdateScan(event.data);
            } else if (event.data.type == "heliupdateinfo") {
                HeliCam.UpdateVehicleInfo(event.data);
            } else if (event.data.type == "disablescan") {
                HeliCam.DisableVehicleInfo();
            } else if (event.data.type == "fingerprintOpen") {
                Fingerprint.Open();
            } else if (event.data.type == "fingerprintClose") {
                Fingerprint.Close();
            } else if (event.data.type == "updateFingerprintId") {
                Fingerprint.Update(event.data);
            }
        });
    };
};

$(document).on('keydown', (event) => {
    switch(event.which) {
        case 27: // ESC
            Fingerprint.Close();
            break;
    }
});
