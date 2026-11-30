import NodeSeekCore

/// Destinations registered in the forum navigation stack.
enum AppDestination: Hashable {
    case post(PostSummary, page: Int, floor: Int?)
    case communityTools
    case recommended
    case luckyDraw
    case rulings(recordID: Int?)
    case connections(follows: Bool, userID: Int)
    case invitations(userID: Int)
    case imageLibrary(userID: Int)
    case stardustTransfer(userID: Int, recipient: MessageRecipient?)
}
