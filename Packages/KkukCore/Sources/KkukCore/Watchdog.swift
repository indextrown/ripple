import Foundation

/// 관리자 권한으로 도는 작은 감시 스크립트.
/// 잠자기를 막은 뒤, 앱이 사라지거나 멈추거나 조건에 닿으면 스스로 되돌립니다.
/// 사용자 폴더에는 아무것도 쓰지 않고, 표시 파일이 있는지와 고친 시각만 읽습니다.
public struct Watchdog: Sendable, Equatable {
    public var owner: Int32
    public var directory: URL
    public var seconds: Int
    public var batteryFloor: Int
    public var tick: Int
    /// 앱이 이 시간 동안 기록을 남기지 않으면 멈춘 것으로 봅니다.
    public var staleAfter: Int

    public init(owner: Int32, directory: URL, seconds: Int, batteryFloor: Int, tick: Int = 3, staleAfter: Int = 30) {
        self.owner = owner
        self.directory = directory
        self.seconds = seconds
        self.batteryFloor = batteryFloor
        self.tick = tick
        self.staleAfter = staleAfter
    }

    public var stopFile: URL { directory.appending(path: "stop") }
    public var beatFile: URL { directory.appending(path: "beat") }

    public var arguments: [String] {
        [String(owner), directory.path(percentEncoded: false), String(seconds), String(batteryFloor), String(tick), String(staleAfter)]
    }

    /// 첫 인자를 셸 스크립트로, 나머지를 그 인자로 넘겨 실행하는 AppleScript.
    /// 값은 모두 따옴표로 감싸므로 폴더 이름에 빈칸이나 따옴표가 있어도 안전합니다.
    public static func launcher(options: String = "") -> String {
        """
        on run argv
          set cmd to "/bin/sh -c " & quoted form of (item 1 of argv) & " kkuk"
          repeat with i from 2 to count of argv
            set cmd to cmd & " " & quoted form of (item i of argv)
          end repeat
          do shell script cmd \(options)
        end run
        """
    }

    public static func script(pmset: String = "/usr/bin/pmset") -> String {
        """
        PATH=/usr/bin:/bin:/usr/sbin:/sbin
        owner=$1; dir=$2; seconds=$3; floor=$4; tick=$5; stale=$6
        restore() { \(pmset) -a disablesleep 0; }
        trap restore EXIT
        trap 'exit 0' INT TERM HUP
        \(pmset) -a disablesleep 1 || exit 1
        end=$(( $(date +%s) + seconds ))
        while sleep "$tick"; do
          now=$(date +%s)
          [ "$now" -ge "$end" ] && break
          [ -e "$dir/stop" ] && break
          kill -0 "$owner" 2>/dev/null || break
          beat=$(stat -f %m "$dir/beat" 2>/dev/null) || break
          [ $(( now - beat )) -gt "$stale" ] && break
          batt=$(\(pmset) -g batt)
          case $batt in
            *"'Battery Power'"*)
              level=$(printf '%s' "$batt" | grep -oE '[0-9]+%' | head -1 | tr -d '%')
              [ -n "$level" ] && [ "$level" -le "$floor" ] && break ;;
          esac
        done
        """
    }
}
