import Foundation
import OsiriXBackupPlugin

@objcMembers
final class MockDicomImage: NSObject {
    dynamic var sopInstanceUID: String
    dynamic var completePath: String

    init(
        uid: String = UUID().uuidString,
        completePath: String = "/tmp/\(UUID().uuidString).dcm"
    ) {
        self.sopInstanceUID = uid
        self.completePath = completePath
        super.init()
    }
}

@objcMembers
final class MockDicomSeries: DicomSeries, SeriesImageProviding {
    dynamic var seriesInstanceUID: String
    dynamic var modality: String
    dynamic var images: [MockDicomImage]

    init(
        uid: String = UUID().uuidString,
        modality: String = "CT",
        images: [MockDicomImage] = []
    ) {
        self.seriesInstanceUID = uid
        self.modality = modality
        self.images = images
        super.init()
    }

    var imageCollection: [Any] { images }
}

@objcMembers
final class MockDicomStudy: DicomStudy, StudyNameProviding, StudySeriesProviding {
    dynamic var studyInstanceUID: String
    dynamic var name: String
    dynamic var date: Date
    dynamic var modality: String
    dynamic var dateAdded: Date?
    dynamic var series: [MockDicomSeries]

    init(
        uid: String = UUID().uuidString,
        name: String = "Mock Study",
        modality: String = "CT",
        date: Date = Date(),
        dateAdded: Date? = nil,
        series: [MockDicomSeries] = []
    ) {
        self.studyInstanceUID = uid
        self.name = name
        self.date = date
        self.modality = modality
        self.dateAdded = dateAdded
        self.series = series
        super.init()
    }

    convenience init(
        seriesCount: Int,
        imagesPerSeries: Int,
        modality: String = "CT"
    ) {
        let series = (0..<seriesCount).map { seriesIndex in
            let images = (0..<imagesPerSeries).map { imageIndex in
                MockDicomImage(uid: "image-\(seriesIndex)-\(imageIndex)")
            }
            return MockDicomSeries(
                uid: "series-\(seriesIndex)",
                modality: modality,
                images: images
            )
        }

        self.init(
            uid: UUID().uuidString,
            name: "Mock Study",
            modality: modality,
            date: Date(),
            series: series
        )
    }

    var studyName: String { name }
    var seriesCollection: [Any] { series }
}
