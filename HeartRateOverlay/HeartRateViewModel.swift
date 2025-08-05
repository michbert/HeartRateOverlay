
import Foundation
import Combine

class HeartRateViewModel: ObservableObject {
    @Published var heartRate: Int = 0
    @Published var connectionState: String = "Initializing..."
    private var heartRateService = HeartRateService()
    private var cancellables = Set<AnyCancellable>()

    init() {
        heartRateService.$heartRate
            .receive(on: DispatchQueue.main)
            .assign(to: \.heartRate, on: self)
            .store(in: &cancellables)
        
        heartRateService.$connectionState
            .receive(on: DispatchQueue.main)
            .assign(to: \.connectionState, on: self)
            .store(in: &cancellables)
    }
}
