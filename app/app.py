from flask import Flask, jsonify, request
import os
import time
import random

app = Flask(__name__)

orders = {}
order_counter = 0

@app.route('/health', methods=['GET'])
def health():
   return jsonify({"status": "healthy", "timestamp": time.time()})

@app.route('/ready', methods=['GET'])
def ready():
   # Simulate dependency check
   return jsonify({"status": "ready", "database": "connected"})

@app.route('/orders', methods=['POST'])
def create_order():
   global order_counter
   order_counter += 1
   order_id = f"ORD-{order_counter:05d}"
   data = request.json or {}
   orders[order_id] = {
       "id": order_id,
       "items": data.get("items", []),
       "status": "pending",
       "created_at": time.time()
   }
   # Simulate processing time
   time.sleep(random.uniform(0.1, 0.5))
   return jsonify(orders[order_id]), 201

@app.route('/orders/<order_id>', methods=['GET'])
def get_order(order_id):
   if order_id in orders:
       return jsonify(orders[order_id])
   return jsonify({"error": "Order not found"}), 404

@app.route('/metrics', methods=['GET'])
def metrics():
   return f"""# HELP orders_total Total number of orders
# TYPE orders_total counter
orders_total {order_counter}
# HELP orders_pending Current pending orders
# TYPE orders_pending gauge
orders_pending {sum(1 for o in orders.values() if o['status'] == 'pending')}
"""

if __name__ == '__main__':
   port = int(os.environ.get('PORT', 5000))
   app.run(host='0.0.0.0', port=port)
