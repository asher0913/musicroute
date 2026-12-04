on run argv
    set installer to item 1 of argv
    set operation to item 2 of argv
    set appPath to item 3 of argv
    set team to item 4 of argv
    set promptText to item 5 of argv
    do shell script ("/bin/bash " & quoted form of installer & " " & quoted form of operation & " " & quoted form of appPath & " " & quoted form of team) with administrator privileges with prompt promptText
end run
