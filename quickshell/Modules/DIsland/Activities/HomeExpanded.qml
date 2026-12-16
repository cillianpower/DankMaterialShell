pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.DDash

DashTabFace {
    id: root

    activityId: "home"
    entryId: root.controller.clockMonth ? "" : DashRegistry.overviewId
    tabComponent: root.controller.clockMonth ? clockMonthTab : overviewTab

    Component {
        id: clockMonthTab
        ClockPageTab {
            live: root.live
            transientSurfaceTracker: root.controller.transientSurfaces
        }
    }

    Component {
        id: overviewTab
        OverviewTab {
            live: root.live
            editMode: root.editMode
            rowBudget: root.controller.dashboardRowBudget
            transientSurfaceTracker: root.controller.transientSurfaces
            onTabRequested: id => root.controller.requestDashTab(id)
        }
    }
}
