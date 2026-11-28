# Puma configuration for production (single process mode)

max_threads_count = ENV.fetch("RAILS_MAX_THREADS") { 5 }
min_threads_count = ENV.fetch("RAILS_MIN_THREADS") { max_threads_count }
threads min_threads_count, max_threads_count

# Accept connections only from this machine. In production, Nginx sits in front
# and asks for the password, so Puma must not be reachable directly.
bind "tcp://127.0.0.1:3000"

environment ENV.fetch("RAILS_ENV") { "production" }

pidfile ENV.fetch("PIDFILE") { "tmp/pids/puma.pid" }

plugin :tmp_restart
