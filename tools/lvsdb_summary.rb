# klayout -b -r tools/lvsdb_summary.rb -rd db=<file.lvsdb>: print the circuit, pin, net and subcircuit mismatches of a
# KLayout LVS database (first 25 of each kind per circuit)
lvs = RBA::LayoutVsSchematic.new
lvs.read($db)
xref = lvs.xref
ok = RBA::NetlistCrossReference::Match
okw = RBA::NetlistCrossReference::MatchWithWarning
def nm(o) o ? o.expanded_name : "-" end
bad_circuits = 0
xref.each_circuit_pair do |cp|
  st = cp.status
  next if st == ok || st == okw
  bad_circuits += 1
  puts "CIRCUIT #{cp.first ? cp.first.name : '-'} | #{cp.second ? cp.second.name : '-'} : #{st.to_s}"
  next unless cp.first && cp.second
  { "pin" => :each_pin_pair, "net" => :each_net_pair, "subcircuit" => :each_subcircuit_pair, "device" => :each_device_pair }.each do |kind, m|
    n = 0; shown = 0
    xref.send(m, cp) do |p|
      next if p.status == ok || p.status == okw
      n += 1
      if shown < 25
        extra = ""
        if kind == "subcircuit"
          extra = " [#{p.first ? p.first.circuit_ref.name : '-'} | #{p.second ? p.second.circuit_ref.name : '-'}]"
        end
        puts "  #{kind} #{nm(p.first)} | #{nm(p.second)} : #{p.status.to_s}#{extra}" rescue puts "  #{kind} ?"
        shown += 1
      end
    end
    puts "  #{kind} mismatches: #{n}" if n > 0
  end
end
puts "circuits not matching: #{bad_circuits}"
